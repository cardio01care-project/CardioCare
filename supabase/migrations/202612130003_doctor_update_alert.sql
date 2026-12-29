CREATE FUNCTION public.cardio_doctor_update_alert(
  p_alert_id uuid,
  p_expected_revision bigint,
  p_expected_permissions_version bigint,
  p_status text DEFAULT NULL,
  p_set_note boolean DEFAULT false,
  p_note text DEFAULT NULL
)
RETURNS TABLE (id uuid, status text, note text, sync_revision bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $rpc$
DECLARE
  v_actor uuid := auth.uid();
  v_patient uuid;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Alert update not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_alert_id IS NULL
     OR p_expected_revision IS NULL OR p_expected_revision < 1
     OR p_expected_permissions_version IS NULL OR p_expected_permissions_version < 1
     OR p_set_note IS NULL
     OR (p_status IS NULL AND NOT p_set_note)
     OR (NOT p_set_note AND p_note IS NOT NULL)
     OR (p_status IS NOT NULL AND p_status NOT IN ('seen', 'inProgress', 'handled'))
  THEN
    RAISE EXCEPTION 'Invalid alert update' USING ERRCODE = '22023';
  END IF;

  SELECT a.patient_id INTO v_patient
  FROM public.alerts AS a
  JOIN private.doctor_patients AS l ON l.patient_id = a.patient_id
  JOIN public.account_roles AS d ON d.user_id = l.doctor_id
  JOIN public.account_roles AS p ON p.user_id = l.patient_id
  WHERE a.id = p_alert_id
    AND l.doctor_id = v_actor AND l.is_active
    AND d.role = 'doctor' AND d.is_active
    AND d.permissions_version = p_expected_permissions_version
    AND p.role = 'patient' AND p.is_active
  FOR SHARE OF l, d, p;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Alert update not authorized' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  UPDATE public.alerts AS a
  SET status = COALESCE(p_status, a.status),
      note = CASE WHEN p_set_note THEN p_note ELSE a.note END
  WHERE a.id = p_alert_id AND a.patient_id = v_patient
    AND a.sync_revision = p_expected_revision
  RETURNING a.id, a.status, a.note, a.sync_revision;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Alert changed; refresh before editing'
      USING ERRCODE = '40001';
  END IF;
END
$rpc$;

REVOKE EXECUTE ON FUNCTION public.cardio_doctor_update_alert(
  uuid, bigint, bigint, text, boolean, text
) FROM PUBLIC, anon, authenticated, service_role;

DO $acl$
DECLARE
  fn constant regprocedure :=
    'public.cardio_doctor_update_alert(uuid,bigint,bigint,text,boolean,text)'::regprocedure;
  r record;
BEGIN
  -- Strip extra named default grants only on this new RPC.
  -- Leave the trusted function owner's administrative rights intact.
  FOR r IN
    SELECT DISTINCT roles.rolname
    FROM pg_catalog.pg_proc AS p
    CROSS JOIN LATERAL pg_catalog.aclexplode(p.proacl) AS a
    JOIN pg_catalog.pg_roles AS roles ON roles.oid = a.grantee
    WHERE p.oid = fn AND a.privilege_type = 'EXECUTE' AND a.grantee <> p.proowner
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM %I', fn, r.rolname);
  END LOOP;
END
$acl$;

GRANT EXECUTE ON FUNCTION public.cardio_doctor_update_alert(
  uuid, bigint, bigint, text, boolean, text
) TO authenticated;

NOTIFY pgrst, 'reload schema';
