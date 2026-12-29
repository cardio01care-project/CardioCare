\set ON_ERROR_STOP on

-- Disposable local Supabase only. Run in a dedicated psql connection as a
-- trusted fixture administrator that can SET ROLE authenticated.
BEGIN;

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
  -- Strip extra named default grants only on this transaction-local RPC.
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

DO $test$
DECLARE
  fn constant regprocedure :=
    'public.cardio_doctor_update_alert(uuid,bigint,bigint,text,boolean,text)'::regprocedure;
  linked constant uuid := gen_random_uuid();
  unlinked constant uuid := gen_random_uuid();
  patient constant uuid := gen_random_uuid();
  assistant constant uuid := gen_random_uuid();
  alert_id constant uuid := gen_random_uuid();
  doctor_version bigint;
  call_version bigint;
  initial_revision bigint;
  revision bigint;
  c record;
  result record;
  actual_state text;
  actual_message text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    WHERE p.oid = fn AND p.prosecdef
      AND p.proowner NOT IN ('anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)
      AND EXISTS (
        SELECT 1 FROM pg_catalog.pg_options_to_table(p.proconfig)
        WHERE option_name = 'search_path' AND option_value IN ('', '""')
      )
  ) OR EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
    ) AS a
    WHERE p.oid = fn AND a.privilege_type = 'EXECUTE'
      AND a.grantee <> p.proowner
      AND (a.grantee <> 'authenticated'::regrole::oid OR a.is_grantable)
  ) OR NOT has_function_privilege('authenticated', fn, 'EXECUTE')
     OR has_function_privilege('anon', fn, 'EXECUTE')
     OR has_function_privilege('service_role', fn, 'EXECUTE')
  THEN
    RAISE EXCEPTION 'FAIL: unexpected RPC metadata or EXECUTE privileges';
  END IF;

  INSERT INTO auth.users (id, raw_user_meta_data) VALUES
    (linked,   '{"name":"Fixture linked doctor"}'),
    (unlinked, '{"name":"Fixture unlinked doctor"}'),
    (patient,  '{"name":"Fixture patient"}'),
    (assistant,'{"name":"Fixture approving assistant"}');

  INSERT INTO public.account_roles (user_id, role, is_active) VALUES
    (linked, 'doctor', true), (unlinked, 'doctor', true),
    (patient, 'patient', true), (assistant, 'secretary', true);

  INSERT INTO private.doctor_patients (patient_id, doctor_id, approved_by, is_active)
  VALUES (patient, linked, assistant, true);

  INSERT INTO public.alerts (id, patient_id, type, severity, occurred_at, simulated)
  VALUES (alert_id, patient, 'sos', 'attention', now(), true);

  EXECUTE 'SET LOCAL ROLE authenticated';
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'FAIL: test is not running as authenticated';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', linked::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', linked, 'role', 'authenticated')::text, true);
  IF auth.uid() IS DISTINCT FROM linked THEN
    RAISE EXCEPTION 'FAIL: wrong linked doctor identity';
  END IF;

  SELECT permissions_version INTO STRICT doctor_version
  FROM public.account_roles WHERE user_id = linked;
  SELECT a.status, a.note, a.sync_revision INTO STRICT result
  FROM public.alerts AS a WHERE a.id = alert_id;
  IF doctor_version <= 1 OR result.status IS DISTINCT FROM 'sent'
     OR result.note IS NOT NULL OR result.sync_revision IS NULL
     OR result.sync_revision < 1 THEN
    RAISE EXCEPTION 'FAIL: unexpected fixture defaults, role version or revision';
  END IF;

  initial_revision := result.sync_revision;
  revision := initial_revision;

  FOR c IN SELECT * FROM (VALUES
    (1, 'seen'::text, false, NULL::text, NULL::text),
    (2, NULL, true, 'Fixture note', 'Fixture note'),
    (3, NULL, true, NULL, NULL)
  ) AS cases(n, next_status, set_note, next_note, expected_note) ORDER BY n
  LOOP
    SELECT * INTO STRICT result FROM public.cardio_doctor_update_alert(
      alert_id, revision, doctor_version, c.next_status, c.set_note, c.next_note
    );
    IF result.id IS DISTINCT FROM alert_id
       OR result.status IS DISTINCT FROM 'seen'
       OR result.note IS DISTINCT FROM c.expected_note
       OR result.sync_revision IS NULL OR result.sync_revision <= revision THEN
      RAISE EXCEPTION 'FAIL [%]: unexpected RPC result or revision', c.n;
    END IF;

    revision := result.sync_revision;
    SELECT a.status, a.note, a.sync_revision INTO STRICT result
    FROM public.alerts AS a WHERE a.id = alert_id;
    IF result.status IS DISTINCT FROM 'seen'
       OR result.note IS DISTINCT FROM c.expected_note
       OR result.sync_revision IS DISTINCT FROM revision THEN
      RAISE EXCEPTION 'FAIL [%]: RPC result was not persisted', c.n;
    END IF;
  END LOOP;

  FOR c IN SELECT * FROM (VALUES
    (4, unlinked, revision, false, 'handled', '42501', 'Alert update not authorized'),
    (5, patient, revision, false, 'handled', '42501', 'Alert update not authorized'),
    (6, linked, revision, true, 'handled', '42501', 'Alert update not authorized'),
    (7, linked, initial_revision, false, 'handled', '40001', 'Alert changed; refresh before editing'),
    (8, linked, revision, false, 'sent', '22023', 'Invalid alert update')
  ) AS cases(n, actor, expected_revision, stale_role, next_status, expected_state,
             expected_message) ORDER BY n
  LOOP
    PERFORM set_config('request.jwt.claim.sub', c.actor::text, true);
    PERFORM set_config('request.jwt.claims',
      jsonb_build_object('sub', c.actor, 'role', 'authenticated')::text, true);
    IF auth.uid() IS DISTINCT FROM c.actor THEN
      RAISE EXCEPTION 'FAIL [%]: wrong simulated identity', c.n;
    END IF;

    SELECT permissions_version INTO STRICT call_version
    FROM public.account_roles WHERE user_id = c.actor;
    IF c.stale_role THEN
      call_version := doctor_version - 1;
    END IF;

    BEGIN
      PERFORM 1 FROM public.cardio_doctor_update_alert(
        alert_id, c.expected_revision, call_version, c.next_status, false, NULL
      );
      RAISE EXCEPTION 'FAIL [%]: forbidden call succeeded', c.n;
    EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE '40001' OR SQLSTATE '22023' THEN
      GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE,
                              actual_message = MESSAGE_TEXT;
      IF actual_state IS DISTINCT FROM c.expected_state
         OR actual_message IS DISTINCT FROM c.expected_message THEN
        RAISE EXCEPTION 'FAIL [%]: unexpected rejection [%] %',
          c.n, actual_state, actual_message;
      END IF;
    END;

    -- Read as the linked doctor after every denial, not as the denied caller.
    PERFORM set_config('request.jwt.claim.sub', linked::text, true);
    PERFORM set_config('request.jwt.claims',
      jsonb_build_object('sub', linked, 'role', 'authenticated')::text, true);
    IF auth.uid() IS DISTINCT FROM linked THEN
      RAISE EXCEPTION 'FAIL [%]: wrong verifier identity', c.n;
    END IF;
    SELECT a.status, a.note, a.sync_revision INTO STRICT result
    FROM public.alerts AS a WHERE a.id = alert_id;
    IF result.status IS DISTINCT FROM 'seen' OR result.note IS NOT NULL
       OR result.sync_revision IS DISTINCT FROM revision THEN
      RAISE EXCEPTION 'FAIL [%]: rejected update changed the alert', c.n;
    END IF;
  END LOOP;
END
$test$;

ROLLBACK;

\echo PASS: alert RPC ACLs, writes, revisions and rejected operations verified; transaction rolled back.

