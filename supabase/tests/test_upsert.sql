\set ON_ERROR_STOP on

-- Run only on a disposable local Supabase database as a fixture administrator.
-- Fixture assertions run as authenticated. No changes are committed.
BEGIN;

INSERT INTO auth.users (id, raw_user_meta_data)
VALUES
  ('e02c2000-0000-4000-8000-00000000000a', '{"name":"Fixture Patient A"}'),
  ('e02c2000-0000-4000-8000-00000000000b', '{"name":"Fixture Patient B"}');

INSERT INTO public.account_roles (user_id, role, is_active)
VALUES
  ('e02c2000-0000-4000-8000-00000000000a', 'patient', true),
  ('e02c2000-0000-4000-8000-00000000000b', 'patient', true);

SET LOCAL ROLE authenticated;

DO $test$
DECLARE
  patient_a constant uuid := 'e02c2000-0000-4000-8000-00000000000a';
  patient_b constant uuid := 'e02c2000-0000-4000-8000-00000000000b';
  actor uuid;
  returned_id uuid;
  expected_bpm integer;
  expected_comment text;
BEGIN
  IF current_user <> 'authenticated' THEN
    RAISE EXCEPTION 'FAIL: test is not running as authenticated';
  END IF;

  -- The same fixture UUID can be used in both tables because each has its own PK.
  FOREACH actor IN ARRAY ARRAY[patient_a, patient_b] LOOP
    PERFORM set_config('request.jwt.claim.sub', actor::text, true);
    PERFORM set_config('request.jwt.claims',
      jsonb_build_object('sub', actor, 'role', 'authenticated')::text, true);
    IF auth.uid() IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'FAIL: wrong simulated patient identity';
    END IF;

    INSERT INTO public.measurements AS m
      (id, patient_id, bpm, simulated, measured_at, created_at)
    VALUES (actor, actor, 72, true, now(), now())
    ON CONFLICT (id) DO UPDATE
      SET patient_id = EXCLUDED.patient_id, bpm = EXCLUDED.bpm,
          simulated = EXCLUDED.simulated, measured_at = EXCLUDED.measured_at,
          created_at = EXCLUDED.created_at
    RETURNING m.id INTO returned_id;
    IF returned_id IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'FAIL: measurements insert RETURNING id';
    END IF;

    expected_bpm := CASE WHEN actor = patient_a THEN 78 ELSE 84 END;
    INSERT INTO public.measurements AS m
      (id, patient_id, bpm, simulated, measured_at, created_at)
    VALUES (actor, actor, expected_bpm, true, now(), now())
    ON CONFLICT (id) DO UPDATE
      SET patient_id = EXCLUDED.patient_id, bpm = EXCLUDED.bpm,
          simulated = EXCLUDED.simulated, measured_at = EXCLUDED.measured_at,
          created_at = EXCLUDED.created_at
    RETURNING m.id INTO returned_id;
    IF returned_id IS DISTINCT FROM actor OR NOT EXISTS (
      SELECT FROM public.measurements
      WHERE id = actor AND patient_id = actor AND bpm = expected_bpm
    ) THEN
      RAISE EXCEPTION 'FAIL: measurements update or stored payload';
    END IF;

    INSERT INTO public.symptoms AS s
      (id, patient_id, symptoms, comment, alert_id, noted_at, created_at)
    VALUES (actor, actor, '[]'::jsonb, 'fixture insert', NULL, now(), now())
    ON CONFLICT (id) DO UPDATE
      SET patient_id = EXCLUDED.patient_id, symptoms = EXCLUDED.symptoms,
          comment = EXCLUDED.comment, alert_id = EXCLUDED.alert_id,
          noted_at = EXCLUDED.noted_at, created_at = EXCLUDED.created_at
    RETURNING s.id INTO returned_id;
    IF returned_id IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'FAIL: symptoms insert RETURNING id';
    END IF;

    expected_comment := CASE WHEN actor = patient_a
      THEN 'fixture A updated' ELSE 'fixture B updated' END;
    INSERT INTO public.symptoms AS s
      (id, patient_id, symptoms, comment, alert_id, noted_at, created_at)
    VALUES (actor, actor, '["fixture"]'::jsonb, expected_comment, NULL, now(), now())
    ON CONFLICT (id) DO UPDATE
      SET patient_id = EXCLUDED.patient_id, symptoms = EXCLUDED.symptoms,
          comment = EXCLUDED.comment, alert_id = EXCLUDED.alert_id,
          noted_at = EXCLUDED.noted_at, created_at = EXCLUDED.created_at
    RETURNING s.id INTO returned_id;
    IF returned_id IS DISTINCT FROM actor OR NOT EXISTS (
      SELECT FROM public.symptoms
      WHERE id = actor AND patient_id = actor AND comment = expected_comment
        AND symptoms = '["fixture"]'::jsonb
    ) THEN
      RAISE EXCEPTION 'FAIL: symptoms update or stored payload';
    END IF;
  END LOOP;

  PERFORM set_config('request.jwt.claim.sub', patient_a::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', patient_a, 'role', 'authenticated')::text, true);
  IF auth.uid() IS DISTINCT FROM patient_a THEN
    RAISE EXCEPTION 'FAIL: patient A identity before cross-patient checks';
  END IF;

  BEGIN
    INSERT INTO public.measurements AS m
      (id, patient_id, bpm, simulated, measured_at, created_at)
    VALUES (patient_b, patient_a, 99, true, now(), now())
    ON CONFLICT (id) DO UPDATE SET bpm = EXCLUDED.bpm
    RETURNING m.id INTO returned_id;
    RAISE EXCEPTION 'FAIL: patient A measurements UPSERT was not denied';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  BEGIN
    INSERT INTO public.symptoms AS s
      (id, patient_id, symptoms, comment, alert_id, noted_at, created_at)
    VALUES (patient_b, patient_a, '[]'::jsonb, 'unexpected write', NULL, now(), now())
    ON CONFLICT (id) DO UPDATE SET comment = EXCLUDED.comment
    RETURNING s.id INTO returned_id;
    RAISE EXCEPTION 'FAIL: patient A symptoms UPSERT was not denied';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  PERFORM set_config('request.jwt.claim.sub', patient_b::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', patient_b, 'role', 'authenticated')::text, true);
  IF auth.uid() IS DISTINCT FROM patient_b OR NOT EXISTS (
    SELECT FROM public.measurements
    WHERE id = patient_b AND patient_id = patient_b AND bpm = 84
  ) OR NOT EXISTS (
    SELECT FROM public.symptoms
    WHERE id = patient_b AND patient_id = patient_b
      AND comment = 'fixture B updated' AND symptoms = '["fixture"]'::jsonb
  ) THEN
    RAISE EXCEPTION 'FAIL: patient B identity or fixture changed';
  END IF;

  RAISE NOTICE 'PASS: both patients can UPSERT their own rows; patient A cannot UPSERT patient B rows';
EXCEPTION WHEN OTHERS THEN
  RAISE EXCEPTION 'FAIL: UPSERT assertions [%] %', SQLSTATE, SQLERRM;
END
$test$;

ROLLBACK;

WITH fixture_ids(id) AS (
  VALUES
    ('e02c2000-0000-4000-8000-00000000000a'::uuid),
    ('e02c2000-0000-4000-8000-00000000000b'::uuid)
), remaining AS (
  SELECT
    (SELECT count(*) FROM auth.users WHERE id IN (SELECT id FROM fixture_ids)) AS auth_users,
    (SELECT count(*) FROM public.account_roles WHERE user_id IN (SELECT id FROM fixture_ids)) AS account_roles,
    (SELECT count(*) FROM public.measurements WHERE id IN (SELECT id FROM fixture_ids)
       OR patient_id IN (SELECT id FROM fixture_ids)) AS measurements,
    (SELECT count(*) FROM public.symptoms WHERE id IN (SELECT id FROM fixture_ids)
       OR patient_id IN (SELECT id FROM fixture_ids)) AS symptoms,
    (SELECT count(*) FROM private.medical_sync_counters
       WHERE patient_id IN (SELECT id FROM fixture_ids)) AS sync_counters
)
SELECT CASE WHEN auth_users + account_roles + measurements + symptoms + sync_counters = 0
            THEN 'PASS: no fixture data remains'
            ELSE 'FAIL: fixture data remains'
       END AS rollback_result,
       remaining.*
FROM remaining;
