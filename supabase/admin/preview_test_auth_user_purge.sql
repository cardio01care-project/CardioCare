-- COPIE DE TRAVAIL : renseigner ARRAY['…'::uuid] uniquement pour des comptes fictifs attestés.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL row_security = off;

WITH RECURSIVE
expected(child, child_col, parent, parent_col, action) AS (
  VALUES
    ('public.account_roles', 'user_id', 'auth.users', 'id', 'r'),
    ('public.measurements', 'patient_id', 'auth.users', 'id', 'c'),
    ('public.alerts', 'patient_id', 'auth.users', 'id', 'c'),
    ('public.symptoms', 'patient_id', 'auth.users', 'id', 'c'),
    ('private.recovery_keys', 'user_id', 'auth.users', 'id', 'c'),
    ('private.medical_sync_counters', 'patient_id', 'auth.users', 'id', 'c'),
    ('private.autonomous_patient_enrollment', 'user_id', 'auth.users', 'id', 'c'),
    ('private.pending_secretaries', 'user_id', 'auth.users', 'id', 'a'),
    ('private.pending_secretaries', 'requested_by', 'auth.users', 'id', 'a'),
    ('private.doctor_patients', 'patient_id', 'public.account_roles', 'user_id', 'a'),
    ('private.doctor_patients', 'doctor_id', 'public.account_roles', 'user_id', 'a'),
    ('private.doctor_patients', 'approved_by', 'public.account_roles', 'user_id', 'a'),
    ('private.doctor_secretaries', 'secretary_id', 'public.account_roles', 'user_id', 'a'),
    ('private.doctor_secretaries', 'doctor_id', 'public.account_roles', 'user_id', 'a'),
    ('private.patient_onboarding', 'patient_id', 'public.account_roles', 'user_id', 'a'),
    ('private.patient_onboarding', 'doctor_id', 'public.account_roles', 'user_id', 'a'),
    ('private.patient_onboarding', 'created_by', 'public.account_roles', 'user_id', 'a'),
    ('private.patient_onboarding', 'approved_by', 'public.account_roles', 'user_id', 'a'),
    ('private.patient_creation_staging', 'secretary_id', 'public.account_roles', 'user_id', 'a'),
    ('private.patient_onboarding_credentials', 'request_id', 'private.patient_onboarding', 'id', 'a')
),
reachable(relid) AS (
  SELECT 'auth.users'::regclass::oid
  UNION
  SELECT fk.conrelid FROM pg_constraint fk
  JOIN reachable r ON fk.confrelid = r.relid
  WHERE fk.contype = 'f'
),
actual AS (
  SELECT fk.oid, format('%I.%I', cn.nspname, ct.relname) AS child,
         ca.attname::text AS child_col,
         format('%I.%I', pn.nspname, pt.relname) AS parent,
         pa.attname::text AS parent_col, fk.confdeltype::text AS action,
         fk.convalidated AS validated
  FROM pg_constraint fk
  JOIN reachable r ON r.relid = fk.confrelid
  JOIN pg_class ct ON ct.oid = fk.conrelid
  JOIN pg_namespace cn ON cn.oid = ct.relnamespace
  JOIN pg_class pt ON pt.oid = fk.confrelid
  JOIN pg_namespace pn ON pn.oid = pt.relnamespace
  LEFT JOIN pg_attribute ca ON ca.attrelid = ct.oid
    AND cardinality(fk.conkey) = 1 AND ca.attnum = fk.conkey[1]
  LEFT JOIN pg_attribute pa ON pa.attrelid = pt.oid
    AND cardinality(fk.confkey) = 1 AND pa.attnum = fk.confkey[1]
  WHERE fk.contype = 'f'
),
unknown AS (
  SELECT format('%s: %s', a.child, pg_get_constraintdef(a.oid)) AS detail
  FROM actual a
  WHERE NOT a.validated OR NOT EXISTS (
    SELECT 1 FROM expected e
    WHERE (e.child, e.child_col, e.parent, e.parent_col, e.action) =
          (a.child, a.child_col, a.parent, a.parent_col, a.action)
  )
  UNION ALL
  SELECT format('Contrainte attendue absente: %s.%s', e.child, e.child_col)
  FROM expected e WHERE NOT EXISTS (
    SELECT 1 FROM actual a
    WHERE (e.child, e.child_col, e.parent, e.parent_col, e.action) =
          (a.child, a.child_col, a.parent, a.parent_col, a.action)
  )
  UNION ALL
  SELECT format('Relation applicative non classée: %I.%I', n.nspname, c.relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname IN ('public', 'private') AND c.relkind IN ('r', 'p', 'f', 'm')
    AND format('%I.%I', n.nspname, c.relname) NOT IN ('auth.users', 'private.autonomous_patient_enrollment', 'private.doctor_patients', 'private.doctor_secretaries', 'private.medical_sync_counters', 'private.patient_creation_staging', 'private.patient_onboarding', 'private.patient_onboarding_credentials', 'private.pending_secretaries', 'private.recovery_keys', 'public.account_roles', 'public.alerts', 'public.measurements', 'public.symptoms')
  UNION ALL
  SELECT format('Relation non ordinaire ou héritée: %s', c.oid::regclass)
  FROM pg_class c
  WHERE c.oid IN (SELECT relid FROM reachable)
    AND (c.relkind <> 'r' OR EXISTS (
      SELECT 1 FROM pg_inherits i WHERE i.inhrelid = c.oid OR i.inhparent = c.oid
    ))
  UNION ALL
  SELECT format('Trigger applicatif de suppression: %s sur %s', t.tgname, t.tgrelid::regclass)
  FROM pg_trigger t
  WHERE t.tgrelid IN (SELECT relid FROM reachable)
    AND NOT t.tgisinternal AND (t.tgtype::int & 8) <> 0
  UNION ALL
  SELECT format('Règle applicative sur %s: %s', w.ev_class::regclass, w.rulename)
  FROM pg_rewrite w WHERE w.ev_class IN (SELECT relid FROM reachable)
),
input(id) AS (SELECT unnest(ARRAY[]::uuid[])),
targets(id) AS (SELECT DISTINCT id FROM input),
checks AS (
  SELECT t.id, 'REFUS' AS kind, 'UUID nul ou en double dans la liste blanche' AS detail
  FROM targets t
  WHERE t.id IS NULL OR (SELECT count(*) FROM input i WHERE i.id = t.id) > 1
  UNION ALL
  SELECT t.id, 'REFUS' AS kind, 'Compte Auth inexistant' AS detail
  FROM targets t WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = t.id)
  UNION ALL
  SELECT t.id, 'REFUS', 'Historique insuffisant: exige un rôle patient inactif en version 1, sans confirmation ni connexion Auth'
  FROM targets t WHERE NOT EXISTS (
    SELECT 1 FROM auth.users u JOIN public.account_roles r ON r.user_id = u.id
    WHERE u.id = t.id AND r.role = 'patient' AND r.is_active = false
      AND r.permissions_version = 1 AND u.email_confirmed_at IS NULL
      AND u.phone_confirmed_at IS NULL
      AND u.last_sign_in_at IS NULL
  )
  UNION ALL
  SELECT t.id, 'INCONNUE', u.detail FROM targets t CROSS JOIN unknown u
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'public.measurements.patient_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM public.measurements x WHERE x.patient_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'public.alerts.patient_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM public.alerts x WHERE x.patient_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'public.symptoms.patient_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM public.symptoms x WHERE x.patient_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.recovery_keys.user_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.recovery_keys x WHERE x.user_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.medical_sync_counters.patient_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.medical_sync_counters x WHERE x.patient_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.autonomous_patient_enrollment.user_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.autonomous_patient_enrollment x WHERE x.user_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.pending_secretaries.user_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.pending_secretaries x WHERE x.user_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.pending_secretaries.requested_by'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.pending_secretaries x WHERE x.requested_by = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.doctor_patients.patient_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.doctor_patients x WHERE x.patient_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.doctor_patients.doctor_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.doctor_patients x WHERE x.doctor_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.doctor_patients.approved_by'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.doctor_patients x WHERE x.approved_by = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.doctor_secretaries.secretary_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.doctor_secretaries x WHERE x.secretary_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.doctor_secretaries.doctor_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.doctor_secretaries x WHERE x.doctor_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.patient_onboarding.patient_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.patient_onboarding x WHERE x.patient_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.patient_onboarding.doctor_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.patient_onboarding x WHERE x.doctor_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.patient_onboarding.created_by'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.patient_onboarding x WHERE x.created_by = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.patient_onboarding.approved_by'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.patient_onboarding x WHERE x.approved_by = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', 'private.patient_creation_staging.secretary_id'
  FROM targets t WHERE EXISTS (SELECT 1 FROM private.patient_creation_staging x WHERE x.secretary_id = t.id)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', format('private.patient_onboarding: demande=%s médecin=%s auteur=%s',
      o.id, o.doctor_id, o.created_by)
  FROM targets t JOIN private.patient_onboarding o
    ON t.id IN (o.patient_id, o.doctor_id, o.created_by, o.approved_by)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', format('private.patient_onboarding_credentials: demande=%s', c.request_id)
  FROM targets t JOIN private.patient_onboarding o
    ON t.id IN (o.patient_id, o.doctor_id, o.created_by, o.approved_by)
  JOIN private.patient_onboarding_credentials c ON c.request_id = o.id
  UNION ALL
  SELECT t.id, 'DEPENDANCE', format('private.patient_creation_staging: demande=%s assistant=%s',
      s.request_id, s.secretary_id)
  FROM targets t LEFT JOIN auth.users u ON u.id = t.id
  JOIN private.patient_creation_staging s
    ON s.secretary_id = t.id OR lower(btrim(s.email)) = lower(btrim(u.email))
  UNION ALL
  SELECT t.id, 'DEPENDANCE', format('private.doctor_patients: patient=%s médecin=%s approbateur=%s',
      d.patient_id, d.doctor_id, d.approved_by)
  FROM targets t JOIN private.doctor_patients d
    ON t.id IN (d.patient_id, d.doctor_id, d.approved_by)
  UNION ALL
  SELECT t.id, 'DEPENDANCE', format('private.doctor_secretaries: assistant=%s médecin=%s',
      d.secretary_id, d.doctor_id)
  FROM targets t JOIN private.doctor_secretaries d
    ON t.id IN (d.secretary_id, d.doctor_id)
)
SELECT t.id,
       CASE WHEN c.kind = 'INCONNUE' THEN 'CONTRAINTE NON IDENTIFIÉE'
            WHEN c.kind = 'DEPENDANCE' THEN 'DÉPENDANCE À EXAMINER'
            WHEN c.kind = 'REFUS' THEN 'SUPPRESSION REFUSÉE'
            ELSE 'SUPPRESSION ÉLIGIBLE' END AS resultat,
       c.kind IS NULL AS eligible,
       coalesce(c.detail, 'Lignes prévues : public.account_roles et auth.users seulement') AS detail
FROM targets t LEFT JOIN checks c ON c.id IS NOT DISTINCT FROM t.id
UNION ALL
SELECT NULL::uuid, 'SUPPRESSION REFUSÉE', false, 'Liste blanche vide'
WHERE NOT EXISTS (SELECT 1 FROM targets)
ORDER BY 1, 2, 4;

ROLLBACK;
