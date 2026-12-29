-- Local disposable database only. No credentials or real accounts.
begin;
-- Force an error after the Auth insert and role assignment, only in this transaction.
create function pg_temp.reject_fixture() returns trigger language plpgsql as $$
begin
  raise exception 'fixture failure' using errcode='P4321';
end $$;
create trigger reject_fixture before insert on private.pending_secretaries
for each row when (new.user_id='00000000-0000-4000-8000-000000000014'::uuid)
execute function pg_temp.reject_fixture();
do $$
declare
  d uuid := gen_random_uuid(); s uuid := gen_random_uuid();
  p uuid := gen_random_uuid(); marker jsonb; k text; replacement text := 'BBBBBBBBBBBBBBBBBBBBBBBB';
  login text := p::text || '@example.invalid';
begin
  insert into auth.users(id,email,raw_user_meta_data) values
    (d,null,null),(p,login,'{"role":"doctor"}');
  insert into public.account_roles(user_id,role,is_active) values(d,'doctor',true),(p,'patient',true);
  marker := jsonb_build_object('cardio_request','pending_secretary','requested_by',d);
  begin
    insert into auth.users(id,raw_app_meta_data)
      values('00000000-0000-4000-8000-000000000014',marker);
    raise exception 'Expected staging failure';
  exception when sqlstate 'P4321' then null; end;
  assert not exists(select from auth.users where id='00000000-0000-4000-8000-000000000014');
  assert not exists(select from public.account_roles where user_id='00000000-0000-4000-8000-000000000014');
  insert into auth.users(id,raw_app_meta_data) values(s,marker);
  assert exists(select from public.account_roles where user_id=s and role='secretary' and not is_active);
  assert exists(select from private.pending_secretaries where user_id=s and requested_by=d);
  update public.account_roles set is_active=false where user_id=d;
  begin
    insert into auth.users(id,raw_app_meta_data) values(gen_random_uuid(),marker);
    raise exception 'Suspended doctor accepted';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from private.pending_secretaries where requested_by=d)=1;
  perform set_config('request.jwt.claim.sub',p::text,true);
  k := replace(public.issue_recovery_key(true),'-','');
  assert public.claim_recovery_key(login,k,replacement)=p;
  assert public.claim_recovery_key(login,k,replacement) is null;
  for i in 1..4 loop
    assert public.claim_recovery_key(login,'invalid',replacement) is null;
  end loop;
  assert public.claim_recovery_key(login,replacement,k) is null;
  assert exists(select from private.recovery_keys where user_id=p and locked_until>now());
  execute 'set local role authenticated';
  begin
    update public.account_roles set role='doctor' where user_id=p;
    raise exception 'Role writable';
  exception when insufficient_privilege then null; end;
  insert into public.alerts(id,patient_id,type,severity,occurred_at)
    values(gen_random_uuid(),p,'demo','normal',now());
  begin
    update public.alerts set note='demo',status='handled' where patient_id=p;
    raise exception 'Clinical fields writable';
  exception when insufficient_privilege then null; end;
  assert not exists(select from public.account_roles where user_id<>p);
  raise notice 'PASS provisioning, suspension, recovery rotation, lockout, role and alert isolation';
end $$;
rollback;
