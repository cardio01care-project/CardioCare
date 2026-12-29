-- Run locally after applying 202612150004 and 202612150005 in a test database.
-- Catalog assertions only. This script creates no fixtures and sends no email.
do $$
declare
  activation regprocedure := 'public.cardio_activate_patient()'::regprocedure;
begin
  if not pg_catalog.has_function_privilege('authenticated', activation, 'EXECUTE')
     or pg_catalog.has_function_privilege('anon', activation, 'EXECUTE')
     or pg_catalog.has_function_privilege('service_role', activation, 'EXECUTE')
     or exists (
       select 1 from pg_catalog.pg_proc p
       cross join lateral pg_catalog.aclexplode(p.proacl) a
       where p.oid = activation and a.grantee = 0 and a.privilege_type = 'EXECUTE'
     ) then
    raise exception 'FAIL: activation RPC ACL';
  end if;
  if not exists (
    select 1 from pg_catalog.pg_proc p
    where p.oid = activation and p.prosecdef and 'search_path=""' = any (p.proconfig)
  ) then
    raise exception 'FAIL: activation RPC security configuration';
  end if;
  if not (select relrowsecurity from pg_catalog.pg_class
          where oid = 'private.patient_identity'::regclass)
     or pg_catalog.has_table_privilege('authenticated', 'private.patient_identity', 'SELECT')
     or pg_catalog.has_table_privilege('anon', 'private.patient_identity', 'SELECT')
     or pg_catalog.has_table_privilege('authenticated', 'private.patient_identity_audit', 'UPDATE,DELETE') then
    raise exception 'FAIL: identity storage or audit exposed';
  end if;
  raise notice 'PASS: activation ACL, security configuration and identity storage isolation';
end;
$$;

-- Integration cases still require fictitious local Auth users and transactional fixtures:
-- 1. Abort an identity insert during the Auth trigger, then assert the Auth
--    user, patient role, onboarding and audit were not committed.
-- 2. Activate with a confirmed email and new password; assert no doctor link
--    exists, and medical table reads/writes are denied until an active link.
-- 3. Refuse activation before password change, for an unrelated account, and
--    when the provisioning assistant's association has been revoked.
