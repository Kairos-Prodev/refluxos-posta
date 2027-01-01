-- Preserve the former reflux workflow as private legacy tables, then start a clean expiry list.
create table if not exists refluxos_private.legacy_reflux_records
  (like refluxos_private.records including all);
create table if not exists refluxos_private.legacy_reflux_requests
  (like refluxos_private.requests including all);

insert into refluxos_private.legacy_reflux_records
  select * from refluxos_private.records on conflict (id) do nothing;
insert into refluxos_private.legacy_reflux_requests
  select * from refluxos_private.requests on conflict (id) do nothing;
delete from refluxos_private.records;
delete from refluxos_private.requests;

revoke all on refluxos_private.legacy_reflux_records,
  refluxos_private.legacy_reflux_requests from public, anon, authenticated;

alter table refluxos_private.records add column if not exists product_name text not null default '';
alter table refluxos_private.records drop constraint if exists records_status_check;
alter table refluxos_private.records add constraint records_status_check
  check (status in ('Em estoque','Retirado'));

create or replace function refluxos_private.validate_record(p jsonb) returns jsonb
language plpgsql set search_path=pg_catalog,refluxos_private as $$
declare s integer; q integer; d date; l text; n text; st text;
begin
  s := (p->>'sector')::integer;
  q := (p->>'quantity')::integer;
  d := (p->>'date')::date;
  l := btrim(p->>'lm');
  n := btrim(p->>'product_name');
  st := p->>'status';
  if s is null or s not between 1 and 15 or q is null or q not between 1 and 1000000
    or d is null or d < date '2000-01-01' or d > date '2100-12-31'
    or l is null or char_length(l) not between 1 and 40 or l !~ '^[A-Za-z0-9./_-]+$'
    or n is null or char_length(n) not between 1 and 120
    or st is null or st not in ('Em estoque','Retirado') then
    raise exception 'Dados do produto inválidos.' using errcode='22023';
  end if;
  return jsonb_build_object('sector',s,'quantity',q,'date',d,'lm',l,
    'product_name',n,'status',st,'id',p->>'id','version',p->>'version');
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format then
  raise exception 'Dados do produto inválidos.' using errcode='22023';
end $$;

create or replace function refluxos_private.apply_record(k text, p jsonb, author_id uuid) returns void
language plpgsql set search_path=pg_catalog,refluxos_private as $$
declare v jsonb; n integer;
begin
  if k = 'create' then
    v := refluxos_private.validate_record(p);
    insert into refluxos_private.records(sector,product_name,lm,quantity,date,status,created_by)
      values ((v->>'sector')::int,v->>'product_name',v->>'lm',(v->>'quantity')::int,
        (v->>'date')::date,v->>'status',author_id);
  elsif k = 'update' then
    v := refluxos_private.validate_record(p);
    update refluxos_private.records set sector=(v->>'sector')::int,
      product_name=v->>'product_name',lm=v->>'lm',quantity=(v->>'quantity')::int,
      date=(v->>'date')::date,status=v->>'status',version=version+1
      where id=(p->>'id')::uuid and version=(p->>'version')::int;
    get diagnostics n = row_count;
    if n=0 then raise exception 'Produto alterado ou removido. Atualize a lista.' using errcode='22023'; end if;
  elsif k = 'delete' then
    delete from refluxos_private.records where id=(p->>'id')::uuid and version=(p->>'version')::int;
    get diagnostics n = row_count;
    if n=0 then raise exception 'Produto alterado ou removido. Atualize a lista.' using errcode='22023'; end if;
    delete from refluxos_private.requests where payload->>'id'=p->>'id';
  else
    raise exception 'Ação inválida.' using errcode='22023';
  end if;
end $$;

