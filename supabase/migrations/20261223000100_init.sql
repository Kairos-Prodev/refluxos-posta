create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create schema if not exists refluxos_private;
revoke all on schema refluxos_private from public, anon, authenticated;

create table refluxos_private.users (
  id uuid primary key default gen_random_uuid(),
  username text not null unique check (username ~ '^[a-z0-9_.-]{3,32}$'),
  password_hash text not null,
  role text not null check (role in ('admin','user')),
  created_at timestamptz not null default now()
);
create table refluxos_private.sessions (
  token_hash text primary key,
  user_id uuid not null references refluxos_private.users on delete cascade,
  expires_at timestamptz not null
);
create table refluxos_private.attempts (
  key text primary key, failures integer not null default 0,
  window_start timestamptz not null default now()
);
create table refluxos_private.sectors (
  id integer primary key check (id between 1 and 15), name text not null default ''
);
insert into refluxos_private.sectors(id) select generate_series(1,15);
create table refluxos_private.records (
  id uuid primary key default gen_random_uuid(),
  sector integer not null references refluxos_private.sectors,
  lm text not null check (char_length(lm) between 1 and 40),
  quantity integer not null check (quantity between 1 and 1000000),
  date date not null,
  status text not null check (status in ('Aguardando espaço','Retornado à logística','Resolvido','Refluxo posta','Refluxo recebimento','Refluxo logística')),
  created_by uuid references refluxos_private.users on delete set null,
  created_at timestamptz not null default now(),
  version integer not null default 1
);
create table refluxos_private.requests (
  id uuid primary key default gen_random_uuid(),
  author uuid references refluxos_private.users on delete set null,
  kind text not null check (kind in ('create','update','delete')),
  payload jsonb not null,
  state text not null default 'pending' check (state in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create table refluxos_private.audit (
  id bigint generated always as identity primary key,
  actor uuid references refluxos_private.users on delete set null,
  action text not null, created_at timestamptz not null default now()
);
-- Private tables are accessible only through the service-role RPC below.
revoke all on all tables in schema refluxos_private from public, anon, authenticated;
revoke all on all sequences in schema refluxos_private from public, anon, authenticated;

create function refluxos_private.validate_password(p text) returns void
language plpgsql as $$
begin
  if p is null or octet_length(p) not between 12 and 72 then
    raise exception 'Senha deve ter de 12 a 72 bytes.' using errcode='22023';
  end if;
end $$;
create function refluxos_private.validate_record(p jsonb) returns jsonb
language plpgsql set search_path=pg_catalog,refluxos_private as $$
declare s integer; q integer; d date; l text; st text;
begin
  s := (p->>'sector')::integer; q := (p->>'quantity')::integer;
  d := (p->>'date')::date; l := btrim(p->>'lm'); st := p->>'status';
  if s is null or s not between 1 and 15 or q is null or q not between 1 and 1000000
    or d is null or d < date '2000-01-01' or d > date '2100-12-31'
    or l is null or char_length(l) not between 1 and 40 or l !~ '^[A-Za-z0-9./_-]+$'
    or st is null or st not in ('Aguardando espaço','Retornado à logística','Resolvido','Refluxo posta','Refluxo recebimento','Refluxo logística') then
    raise exception 'Dados do refluxo inválidos.' using errcode='22023';
  end if;
  return jsonb_build_object('sector',s,'quantity',q,'date',d,'lm',l,'status',st,
    'id',p->>'id','version',p->>'version');
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format then
  raise exception 'Dados do refluxo inválidos.' using errcode='22023';
end $$;
create function refluxos_private.apply_record(k text, p jsonb, author_id uuid) returns void
language plpgsql set search_path=pg_catalog,refluxos_private as $$
declare v jsonb; n integer;
begin
  if k = 'create' then
    v := refluxos_private.validate_record(p);
    insert into refluxos_private.records(sector,lm,quantity,date,status,created_by)
      values ((v->>'sector')::int,v->>'lm',(v->>'quantity')::int,(v->>'date')::date,v->>'status',author_id);
  elsif k = 'update' then
    v := refluxos_private.validate_record(p);
    update refluxos_private.records set sector=(v->>'sector')::int,lm=v->>'lm',
      quantity=(v->>'quantity')::int,date=(v->>'date')::date,status=v->>'status',version=version+1
      where id=(p->>'id')::uuid and version=(p->>'version')::int;
    get diagnostics n = row_count;
    if n=0 then raise exception 'Registro alterado ou removido. Atualize a lista.' using errcode='22023'; end if;
  elsif k = 'delete' then
    delete from refluxos_private.records where id=(p->>'id')::uuid and version=(p->>'version')::int;
    get diagnostics n = row_count;
    if n=0 then raise exception 'Registro alterado ou removido. Atualize a lista.' using errcode='22023'; end if;
    delete from refluxos_private.requests where payload->>'id'=p->>'id';
  else raise exception 'Ação inválida.' using errcode='22023';
  end if;
end $$;

create function public.refluxos_api(p_action text, p_token text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog,extensions,refluxos_private as $$
declare u refluxos_private.users%rowtype; target refluxos_private.users%rowtype;
  a refluxos_private.attempts%rowtype; ip_attempt refluxos_private.attempts%rowtype;
  r refluxos_private.requests%rowtype;
  uname text; pw text; tok text; keyhash text; iphash text; client_ip text;
  okpass boolean; k text; v jsonb;
  result jsonb; i integer;
begin
  if p_action='login' then
    uname := lower(btrim(coalesce(p_data->>'username','')));
    pw := coalesce(p_data->>'password','');
    -- Cloudflare overwrites this header at its trusted edge. Store only hashes.
    client_ip := left(btrim(coalesce(p_data->>'_client_ip','')),64);
    if client_ip !~ '^[0-9a-fA-F:.]+$' then client_ip := ''; end if;
    if client_ip = '' then client_ip := 'unavailable:'||left(uname,100); end if;
    keyhash := encode(extensions.digest('account:'||left(uname,100)||':'||client_ip,'sha256'),'hex');
    iphash := encode(extensions.digest('ip:'||client_ip,'sha256'),'hex');
    insert into refluxos_private.attempts(key) values(keyhash) on conflict do nothing;
    insert into refluxos_private.attempts(key) values(iphash) on conflict do nothing;
    select * into a from refluxos_private.attempts where key=keyhash for update;
    select * into ip_attempt from refluxos_private.attempts where key=iphash for update;
    if a.window_start < now()-interval '10 minutes' then
      update refluxos_private.attempts set failures=0,window_start=now() where key=keyhash;
      a.failures := 0;
    end if;
    if ip_attempt.window_start < now()-interval '10 minutes' then
      update refluxos_private.attempts set failures=0,window_start=now() where key=iphash;
      ip_attempt.failures := 0;
    end if;
    if a.failures >= 5 or ip_attempt.failures >= 20 then
      return jsonb_build_object('ok',false,'error','Muitas tentativas. Aguarde até 10 minutos.');
    end if;
    select * into u from refluxos_private.users where username=uname;
    -- A dummy bcrypt check also runs for unknown accounts.
    okpass := extensions.crypt(left(pw,72),coalesce(u.password_hash,
      '$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy')) = u.password_hash;
    if u.id is null or not coalesce(okpass,false) or octet_length(pw)>72 then
      update refluxos_private.attempts set failures=failures+1 where key in (keyhash,iphash);
      return jsonb_build_object('ok',false,'error','Usuário ou senha inválidos.');
    end if;
    delete from refluxos_private.attempts where key=keyhash;
    delete from refluxos_private.sessions where expires_at < now();
    delete from refluxos_private.attempts where window_start < now()-interval '1 day';
    tok := encode(extensions.gen_random_bytes(32),'hex');
    insert into refluxos_private.sessions values(encode(extensions.digest(tok,'sha256'),'hex'),u.id,now()+interval '8 hours');
    return jsonb_build_object('ok',true,'data',jsonb_build_object('token',tok,'username',u.username,'role',u.role));
  end if;
  if p_token is null or p_token !~ '^[a-f0-9]{64}$' then
    return jsonb_build_object('ok',false,'error','Sessão expirada. Entre novamente.','auth',false);
  end if;
  keyhash := encode(extensions.digest(p_token,'sha256'),'hex');
  select us.* into u from refluxos_private.users us join refluxos_private.sessions s on s.user_id=us.id
    where s.token_hash=keyhash and s.expires_at>now();
  if u.id is null then return jsonb_build_object('ok',false,'error','Sessão expirada. Entre novamente.','auth',false); end if;
  if p_action='logout' then
    delete from refluxos_private.sessions where token_hash=keyhash;
  elsif p_action='snapshot' then
    result := jsonb_build_object('username',u.username,'role',u.role,
      'sectors',(select jsonb_agg(to_jsonb(s) order by s.id) from refluxos_private.sectors s),
      'records',coalesce((select jsonb_agg((to_jsonb(t)-'created_by') || jsonb_build_object('author',coalesce(us.username,'Conta removida')) order by t.created_at desc)
        from refluxos_private.records t left join refluxos_private.users us on us.id=t.created_by),'[]'::jsonb),
      'requests',coalesce((select jsonb_agg(to_jsonb(t) || jsonb_build_object('author_name',coalesce(us.username,'Conta removida')) order by t.created_at desc)
        from refluxos_private.requests t left join refluxos_private.users us on us.id=t.author
        where u.role='admin' or t.author=u.id),'[]'::jsonb),
      'users',case when u.role='admin' then coalesce((select jsonb_agg(jsonb_build_object('id',id,'username',username,'role',role) order by username)
        from refluxos_private.users),'[]'::jsonb) else '[]'::jsonb end);
  elsif p_action='record' then
    k := p_data->>'kind'; v := p_data->'payload';
    if k not in ('create','update','delete') or k is null then raise exception 'Ação inválida.' using errcode='22023'; end if;
    if u.role='admin' then
      perform refluxos_private.apply_record(k,v,u.id);
      insert into refluxos_private.audit(actor,action) values(u.id,'record_'||k);
    else
      if k in ('create','update') then v := refluxos_private.validate_record(v); end if;
      if k in ('update','delete') and not exists(select 1 from refluxos_private.records where id=(v->>'id')::uuid and version=(v->>'version')::int) then
        raise exception 'Registro alterado ou removido. Atualize a lista.' using errcode='22023';
      end if;
      insert into refluxos_private.requests(author,kind,payload) values(u.id,k,v);
    end if;
  elsif u.role <> 'admin' then
    return jsonb_build_object('ok',false,'error','Permissão insuficiente.');
  elsif p_action='review' then
    select * into r from refluxos_private.requests where id=(p_data->>'id')::uuid for update;
    if r.id is null or r.state<>'pending' then raise exception 'Solicitação indisponível.' using errcode='22023'; end if;
    if p_data->>'decision'='approve' then
      perform refluxos_private.apply_record(r.kind,r.payload,r.author);
      update refluxos_private.requests set state='approved',payload='{}',reviewed_at=now() where id=r.id;
    elsif p_data->>'decision'='reject' then
      update refluxos_private.requests set state='rejected',payload='{}',reviewed_at=now() where id=r.id;
    else raise exception 'Decisão inválida.' using errcode='22023'; end if;
    insert into refluxos_private.audit(actor,action) values(u.id,'request_review');
  elsif p_action='create_user' then
    uname := lower(btrim(p_data->>'username')); pw := p_data->>'password';
    if uname is null or uname !~ '^[a-z0-9_.-]{3,32}$' then raise exception 'Usuário inválido.' using errcode='22023'; end if;
    perform refluxos_private.validate_password(pw);
    if exists(select 1 from refluxos_private.users where username=uname) then raise exception 'Usuário já existe.' using errcode='22023'; end if;
    insert into refluxos_private.users(username,password_hash,role) values(uname,extensions.crypt(pw,extensions.gen_salt('bf',10)),'user');
    insert into refluxos_private.audit(actor,action) values(u.id,'user_create');
  elsif p_action in ('delete_user','reset_password') then
    select * into target from refluxos_private.users where id=(p_data->>'id')::uuid for update;
    if target.id is null or target.role='admin' then raise exception 'Conta indisponível para esta ação.' using errcode='22023'; end if;
    if p_action='delete_user' then
      delete from refluxos_private.requests where author=target.id;
      delete from refluxos_private.users where id=target.id;
    else
      pw := p_data->>'password'; perform refluxos_private.validate_password(pw);
      update refluxos_private.users set password_hash=extensions.crypt(pw,extensions.gen_salt('bf',10)) where id=target.id;
      delete from refluxos_private.sessions where user_id=target.id;
    end if;
    insert into refluxos_private.audit(actor,action) values(u.id,p_action);
  elsif p_action='sectors' then
    if jsonb_typeof(p_data->'names') is distinct from 'array' or jsonb_array_length(p_data->'names')<>15 then
      raise exception 'Setores inválidos.' using errcode='22023'; end if;
    for i in 1..15 loop
      if char_length(coalesce(p_data->'names'->>(i-1),''))>60 then raise exception 'Nome muito longo.' using errcode='22023'; end if;
      update refluxos_private.sectors set name=btrim(coalesce(p_data->'names'->>(i-1),'')) where id=i;
    end loop;
  elsif p_action='purge' then
    delete from refluxos_private.sessions where expires_at<now();
    delete from refluxos_private.attempts where window_start<now()-interval '1 day';
    delete from refluxos_private.requests where state<>'pending' and reviewed_at<now()-interval '90 days';
    delete from refluxos_private.audit where created_at<now()-interval '90 days';
  else return jsonb_build_object('ok',false,'error','Ação desconhecida.');
  end if;
  return jsonb_build_object('ok',true,'data',coalesce(result,'{}'::jsonb));
exception
  when sqlstate '22023' then return jsonb_build_object('ok',false,'error',sqlerrm);
  when invalid_text_representation or numeric_value_out_of_range or datetime_field_overflow or invalid_datetime_format then
    return jsonb_build_object('ok',false,'error','Dados inválidos.');
end $$;
revoke all on function public.refluxos_api(text,text,jsonb) from public, anon, authenticated;
grant execute on function public.refluxos_api(text,text,jsonb) to service_role;
revoke all on all functions in schema refluxos_private from public, anon, authenticated;

