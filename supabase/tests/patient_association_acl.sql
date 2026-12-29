begin;

do $$
begin
  if not pg_catalog.has_function_privilege(
      'service_role', 'public.cardio_view_patient_cin(uuid,uuid)', 'EXECUTE')
    or pg_catalog.has_function_privilege(
      'authenticated', 'public.cardio_view_patient_cin(uuid,uuid)', 'EXECUTE')
    or pg_catalog.has_function_privilege(
      'anon', 'public.cardio_view_patient_cin(uuid,uuid)', 'EXECUTE')
    or pg_catalog.has_table_privilege('authenticated', 'private.patient_identity', 'SELECT,INSERT,UPDATE')
    or pg_catalog.has_table_privilege('authenticated', 'private.patient_identity_audit', 'INSERT,UPDATE,DELETE')
  then
    raise exception 'FAIL: direct identity or audit access';
  end if;

  if not pg_catalog.has_function_privilege(
    'authenticated', 'public.cardio_verify_patient_identity(uuid)', 'EXECUTE')
    or pg_catalog.has_function_privilege(
    'anon', 'public.cardio_verify_patient_identity(uuid)', 'EXECUTE')
    or pg_catalog.has_function_privilege(
    'anon', 'public.cardio_approve_patient_association(uuid)', 'EXECUTE')
  then
    raise exception 'FAIL: identity verification or approval ACL';
  end if;
  raise notice 'PASS: patient association function and table ACL';
end;
$$;

rollback;
