-- Execute somente em projeto de homologação, após a migração.
-- Todas as alterações são revertidas ao final.
begin;
do $$
declare a jsonb; u jsonb; r jsonb; admin_token text; user_token text;
  req uuid; rec uuid; i integer;
begin
  insert into refluxos_private.users(username,password_hash,role)
    values('test_admin_qa',extensions.crypt('Admin-Test-Password-123',extensions.gen_salt('bf',10)),'admin');
  a := public.refluxos_api('login','', '{"username":"test_admin_qa","password":"Admin-Test-Password-123"}');
  if not (a->>'ok')::boolean then raise exception 'Falha no login admin'; end if;
  admin_token := a->'data'->>'token';
  r := public.refluxos_api('create_user',admin_token,'{"username":"test_user_qa","password":"User-Test-Password-123"}');
  if not (r->>'ok')::boolean then raise exception 'Falha ao criar usuário'; end if;
  u := public.refluxos_api('login','','{"username":"test_user_qa","password":"User-Test-Password-123"}');
  user_token := u->'data'->>'token';
  r := public.refluxos_api('create_user',user_token,'{"username":"intruso","password":"User-Test-Password-123"}');
  if (r->>'ok')::boolean then raise exception 'Escalada de privilégio'; end if;
  r := public.refluxos_api('snapshot','0000000000000000000000000000000000000000000000000000000000000000','{}');
  if (r->>'ok')::boolean then raise exception 'Sessão falsa aceita'; end if;
  r := public.refluxos_api('record',user_token,'{"kind":"create","payload":{"sector":1,"product_name":"Teste","lm":"x'' OR 1=1 --","quantity":1,"date":"2026-01-01","status":"Em estoque"}}');
  if (r->>'ok')::boolean then raise exception 'Entrada inválida aceita'; end if;
  r := public.refluxos_api('record',user_token,'{"kind":"create","payload":{"sector":1,"product_name":"Produto QA","lm":"QA123","quantity":1,"date":"2026-01-01","status":"Em estoque"}}');
  if not (r->>'ok')::boolean then raise exception 'Solicitação falhou'; end if;
  select id into req from refluxos_private.requests where payload->>'lm'='QA123' and state='pending' limit 1;
  r := public.refluxos_api('review',user_token,jsonb_build_object('id',req,'decision','approve'));
  if (r->>'ok')::boolean then raise exception 'Aprovação indevida'; end if;
  r := public.refluxos_api('review',admin_token,jsonb_build_object('id',req,'decision','approve'));
  if not (r->>'ok')::boolean then raise exception 'Aprovação falhou'; end if;
  select id into rec from refluxos_private.records where lm='QA123' limit 1;
  if rec is null then raise exception 'Registro ausente'; end if;
  r := public.refluxos_api('record',admin_token,jsonb_build_object('kind','delete','payload',jsonb_build_object('id',rec,'version',999)));
  if (r->>'ok')::boolean then raise exception 'Versão inválida aceita'; end if;
  for i in 1..5 loop
    perform public.refluxos_api('login','','{"username":"test_user_qa","password":"errada"}');
  end loop;
  r := public.refluxos_api('login','','{"username":"test_user_qa","password":"User-Test-Password-123"}');
  if (r->>'ok')::boolean then raise exception 'Bloqueio de tentativas falhou'; end if;
  insert into refluxos_private.users(username,password_hash,role)
    values('test_user_ip_qa',extensions.crypt('User-Test-Password-123',extensions.gen_salt('bf',10)),'user');
  for i in 1..5 loop
    perform public.refluxos_api('login','',
      jsonb_build_object('username','test_user_ip_qa','password','errada','_client_ip','198.51.100.10'));
  end loop;
  r := public.refluxos_api('login','',
    '{"username":"test_user_ip_qa","password":"User-Test-Password-123","_client_ip":"203.0.113.20"}');
  if not (r->>'ok')::boolean then raise exception 'Falhas em outro IP bloquearam a conta'; end if;
end $$;
rollback;

