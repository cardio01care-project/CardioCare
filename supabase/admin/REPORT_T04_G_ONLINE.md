# T04-G Online — CardioCare-Test

**Verdict : PARTIELLEMENT VALIDÉ. Aucune purge autorisée.**

## A. Cible et accès

La référence enregistrée dans `supabase/.temp/project-ref` et la référence du
fichier `supabase/.temp/linked-project.json` concordent avec
**CardioCare-Test — tybbihnifjpotqfzptol**. La branche `main` et l’étiquette
`PRODUCTION` proviennent du périmètre fourni. Elles restent à confirmer dans
le Dashboard avant toute requête. La liaison mémorisée ne prouve pas une
session distante ouverte. Aucun connecteur SQL ni session Dashboard
authentifiée utilisable n’a été établi pour cette cible dans cette session.
Aucun catalogue distant ni compte Auth n’a été interrogé.

## B. Inventaire et comparaison

Le contrat versionné contient **9 FK directes et 11 indirectes**. Le relevé
fourni mentionne **19 FK directes en ligne**. Les dix supplémentaires restent
non identifiées. Les intitulés de FK générés par PostgreSQL ne servent pas de
critère de comparaison. La requête compare les deux tables, les colonnes
dans l’ordre et la règle référentielle. Une règle différente apparaît
comme une signature en ligne hors contrat et une signature locale absente
en ligne. Une définition équivalente mais non validée est signalée séparément.

Dans le SQL Editor de **CardioCare-Test / main / PRODUCTION**, exécuter les deux
SELECT suivants. Retourner les résultats de catalogue, sans données de compte.

```sql
WITH expected(child, cols, parent, refcols, action) AS (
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
), remote AS (
  SELECT fk.oid, fk.conname AS nom, fk.convalidated AS validee,
         format('%I.%I', ns.nspname, ct.relname) AS child,
         format('%I.%I', ps.nspname, pt.relname) AS parent,
         fk.confdeltype::text AS action, k.cols, k.refcols
  FROM pg_catalog.pg_constraint fk
  JOIN pg_catalog.pg_class ct ON ct.oid = fk.conrelid
  JOIN pg_catalog.pg_namespace ns ON ns.oid = ct.relnamespace
  JOIN pg_catalog.pg_class pt ON pt.oid = fk.confrelid
  JOIN pg_catalog.pg_namespace ps ON ps.oid = pt.relnamespace
  CROSS JOIN LATERAL (
    SELECT string_agg(quote_ident(ca.attname), ', ' ORDER BY u.ord) AS cols,
           string_agg(quote_ident(pa.attname), ', ' ORDER BY u.ord) AS refcols
    FROM unnest(fk.conkey, fk.confkey) WITH ORDINALITY u(c, p, ord)
    JOIN pg_catalog.pg_attribute ca ON ca.attrelid = ct.oid AND ca.attnum = u.c
    JOIN pg_catalog.pg_attribute pa ON pa.attrelid = pt.oid AND pa.attnum = u.p
  ) k
  WHERE fk.contype = 'f'
    AND format('%I.%I', ps.nspname, pt.relname) IN
        ('auth.users', 'public.account_roles', 'private.patient_onboarding')
)
SELECT r.nom AS contrainte,
       coalesce(r.child, e.child) AS "table",
       coalesce(r.cols, e.cols) AS colonne,
       CASE coalesce(r.action, e.action)
         WHEN 'r' THEN 'RESTRICT' WHEN 'a' THEN 'NO ACTION'
         WHEN 'c' THEN 'CASCADE' WHEN 'n' THEN 'SET NULL'
         WHEN 'd' THEN 'SET DEFAULT'
       END AS regle_delete,
       e.child IS NOT NULL AS presente_localement,
       r.oid IS NOT NULL AS presente_en_ligne,
       coalesce(r.parent, e.parent) AS table_referencee,
       coalesce(r.refcols, e.refcols) AS colonnes_referencees,
       r.validee,
       count(r.oid) FILTER (WHERE r.parent = 'auth.users') OVER () AS total_fk_directes_en_ligne,
       count(r.oid) FILTER (
         WHERE r.parent = 'auth.users' AND e.child IS NULL
       ) OVER () AS fk_directes_hors_contrat
FROM expected e
FULL JOIN remote r USING (child, cols, parent, refcols, action)
ORDER BY table_referencee, "table", colonne, contrainte;
```

```sql
WITH RECURSIVE graphe(relid) AS (
  SELECT to_regclass('auth.users')::oid
  UNION
  SELECT fk.conrelid
  FROM pg_catalog.pg_constraint fk
  JOIN graphe g ON g.relid = fk.confrelid
  WHERE fk.contype = 'f'
)
SELECT format('%I.%I', ns.nspname, c.relname) AS "table",
       t.tgname AS trigger,
       t.tgenabled AS etat,
       t.tgisinternal AS interne,
       fk.conname AS contrainte_associee,
       fn.proname AS fonction,
       fn.prosecdef AS security_definer,
       pg_catalog.pg_get_triggerdef(t.oid, true) AS definition
FROM pg_catalog.pg_trigger t
JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
JOIN pg_catalog.pg_namespace ns ON ns.oid = c.relnamespace
JOIN pg_catalog.pg_proc fn ON fn.oid = t.tgfoid
LEFT JOIN pg_catalog.pg_constraint fk ON fk.oid = t.tgconstraint
WHERE t.tgrelid IN (SELECT relid FROM graphe)
   OR EXISTS (
     SELECT 1 FROM pg_catalog.pg_constraint f
     WHERE f.oid = t.tgconstraint AND f.confrelid IN (SELECT relid FROM graphe)
   )
ORDER BY "table", trigger;
```

## C–E. Comptes, associations et prévisualisation

Aucun UUID n’a été explicitement désigné pour cette phase. Aucun compte
n’a été vérifié et aucune prévisualisation en ligne n’a été exécutée.
Après réconciliation du catalogue et désignation des UUID, utiliser une
copie de [la prévisualisation](preview_test_auth_user_purge.sql) avec ces seuls
UUID. Elle ouvre une transaction READ ONLY, contrôle Auth et le rôle, puis
recherche dossiers, credentials, staging, données médicales, dépendances
techniques et associations. Une ligne protégée, active ou inactive, refuse
la purge. Examiner particulièrement `doctor_patients`, `doctor_secretaries`,
`pending_secretaries` et `patient_onboarding`.

La prévisualisation distingue l’éligibilité, les dépendances et le catalogue
inconnu. L’état d’activation incertain est un refus « Historique insuffisant »,
et non un verdict autonome. Le rôle inactif ne démontre pas qu’un compte n’a
jamais été activé. L’attestation de l’opérateur reste nécessaire. Aucun résultat
de prévisualisation ne valide à lui seul une suppression. Les FK supplémentaires
trouvées dans le catalogue devront être examinées pour les UUID désignés.

## F–G. Audit statique de la purge et limites

Le [script existant](purge_test_auth_users.sql) est le script présenté pour
revue, **sans autorisation d’exécution**. Il contient une liste blanche vide,
une transaction explicite et un verrou de table SHARE ROW EXCLUSIVE incluant
Auth et les dépendances connues. Il revalide le lot sous verrou, ne cible
que les UUID fournis et ne possède que deux instructions de suppression,
sur `account_roles` et `auth.users`. Il contrôle les nombres de lignes et les
références résiduelles connues, puis force la vérification des contraintes
différées avant validation. En cas d’exception, la transaction est invalidée.
Aucun changement de CASCADE ou RESTRICT ni nettoyage d’association n’est prévu.

Il s’agit d’une lecture du code. Atomicité, verrouillage effectif, rollback,
absence d’orphelins et comportement du schéma Online n’ont pas été testés.
Aucun test destructif, même avec rollback, n’a été lancé. Les références
sans FK hors des schémas inspectés, les dix contraintes non réconciliées et
l’activation historique restent des risques. Les anciens tests locaux sont
hors périmètre. Une nouvelle approbation explicite est requise pour toute
opération destructive future, après preuve de toutes les conditions.
