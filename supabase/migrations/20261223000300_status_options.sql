-- Add the new status choices while keeping old records readable and editable.
alter table refluxos_private.records
  drop constraint if exists records_status_check;

alter table refluxos_private.records
  add constraint records_status_check check (status in (
    'Aguardando espaço', 'Retornado à logística', 'Resolvido',
    'Refluxo posta', 'Refluxo recebimento', 'Refluxo logística'
  ));

create or replace function refluxos_private.validate_record(p jsonb) returns jsonb
language plpgsql set search_path=pg_catalog,refluxos_private as $$
declare s integer; q integer; d date; l text; st text;
begin
  s := (p->>'sector')::integer; q := (p->>'quantity')::integer;
  d := (p->>'date')::date; l := btrim(p->>'lm'); st := p->>'status';
  if s is null or s not between 1 and 15 or q is null or q not between 1 and 1000000
    or d is null or d < date '2000-01-01' or d > date '2100-12-31'
    or l is null or char_length(l) not between 1 and 40 or l !~ '^[A-Za-z0-9./_-]+$'
    or st is null or st not in (
      'Aguardando espaço', 'Retornado à logística', 'Resolvido',
      'Refluxo posta', 'Refluxo recebimento', 'Refluxo logística'
    ) then
    raise exception 'Dados do refluxo inválidos.' using errcode='22023';
  end if;
  return jsonb_build_object('sector',s,'quantity',q,'date',d,'lm',l,'status',st,
    'id',p->>'id','version',p->>'version');
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format then
  raise exception 'Dados do refluxo inválidos.' using errcode='22023';
end $$;

