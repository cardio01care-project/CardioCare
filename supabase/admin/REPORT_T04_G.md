# T04-G — Validation des outils de purge

**Verdict : PARTIELLEMENT VALIDÉ.** Sept contrôles statiques réussis. Vingt-huit
scénarios PostgreSQL préparés, zéro exécuté, zéro échec d’exécution observé.
Ce résultat n’autorise aucune purge réelle.

## Environnement

Aucun exécutable `psql`, `postgres`, `initdb` ou `pg_ctl` disponible dans le
PATH, aucun processus PostgreSQL observé et aucun dossier d’installation
standard détecté. Le contrôle des services Windows par CIM a été refusé.
Une installation native ailleurs reste possible, mais aucune instance locale
jetable n’a pu être identifiée avec certitude. Aucun serveur démarré, aucun
logiciel installé, aucune connexion PostgreSQL tentée.

## Fichiers et lancement ultérieur

- `tests/fixtures_t04g.sql` reproduit les vingt FK du contrat avec des UUID
  et adresses fictifs. C’est un schéma PostgreSQL minimal, sans GoTrue,
  sans triggers métier ni RLS Supabase.
- `tests/run_t04g.ps1` soumet les deux scripts d’administration depuis des
  copies en mémoire. Les listes blanches du dépôt restent vides. Le lanceur
  vérifie qu’un processus PostgreSQL natif écoute sur le port choisi, utilise
  uniquement `127.0.0.1`, puis crée une base au nom aléatoire. Il vérifie
  l’identité de la base avant les fixtures. Il laisse la base jetable en place
  pour inspection et ne réutilise aucune base CardioCare.

Après identification d’une instance native locale dédiée et validation de
l’utilisation réelle, ouvrir PowerShell 7 dans la racine du dépôt et lancer :

```powershell
./supabase/admin/tests/run_t04g.ps1 -RunDisposable -Port 5432 -User UTILISATEUR_LOCAL
```

Le compte PostgreSQL local doit pouvoir créer une base et inspecter toutes les
lignes des fixtures. Utiliser une authentification locale préconfigurée. Aucun
mot de passe ne doit figurer dans la commande ou les fichiers.

## Contrôles réalisés

| Contrôle | Résultat statique |
|---|---|
| Bloc de politique comparé en normalisant uniquement l’expression de la liste | Identique |
| Prévisualisation `READ ONLY`, sans verbe d’écriture et avec rollback final | Conforme |
| Listes blanches d’origine | Vides dans les deux fichiers |
| Cibles d’écriture de la purge | Seulement `public.account_roles` et `auth.users` |
| Ordre des gardes | Verrouillage, examen des dépendances, refus éventuel, puis suppression |
| Décompte de la liste de FK | 9 directes et 11 indirectes |
| Analyse syntaxique du lanceur par le parseur PowerShell | Zéro erreur |

## Scénarios préparés

| Famille | Scénarios | Résultat |
|---|---|---|
| Prévisualisation | Liste vide, UUID inexistant, éligible, actif, e-mail confirmé, connexion enregistrée, onboarding, staging, données médicales, lien inactif, FK inconnue | 11 non exécutés |
| Refus de purge | Liste vide, UUID inexistant, mesure, alerte, symptôme, lien Patient inactif, lien Assistant inactif, onboarding, credentials, staging, FK inconnue | 11 non exécutés |
| Atomicité négative | Lot mixte, exception injectée après suppression du rôle et avant suppression Auth | 2 non exécutés |
| Purges positives | Un compte, deux comptes éligibles dans un lot | 2 non exécutés |
| Vérifications finales | Conservation de la référence inconnue et de son compte, état des contraintes et de leurs triggers | 2 non exécutés |

Après chaque scénario négatif ou de prévisualisation, le lanceur compare
l’intégralité des lignes des quatorze tables de fixtures avant et après.
L’exception injectée se trouve uniquement dans une copie en mémoire du script.
Pour les scénarios positifs, l’état attendu exclut seulement les lignes Auth et
de rôle des UUID explicitement éligibles. La comparaison couvre les témoins,
les données médicales et les liens inactifs. Ces assertions sont préparées.
Aucune preuve d’exécution du rollback, des cascades ou de l’absence d’orphelins
n’a été recueillie à ce stade.

## Catalogue et limites

Les migrations locales déclarent neuf références directes vers `auth.users` :
`account_roles.user_id`, les trois `patient_id` des tables médicales, les
deux colonnes de `pending_secretaries`, ainsi que `recovery_keys.user_id`,
`medical_sync_counters.patient_id` et `autonomous_patient_enrollment.user_id`.
Les onze indirectes sont les trois de `doctor_patients`, les deux de
`doctor_secretaries`, les quatre de `patient_onboarding`, celle de
`patient_creation_staging` vers `account_roles`, et celle des credentials
vers `patient_onboarding`.

Le relevé distant de 19 FK directes laisse dix entrées non réconciliées.
Leurs noms et leurs règles sont inconnus. Elles pourraient relever du schéma
Supabase ou d’un écart de migrations. Aucune attribution n’est confirmée.
Le scénario de FK supplémentaire simule cet écart et attend un refus.

Aucun défaut de sécurité des scripts T04-F n’a été démontré par un test
PostgreSQL. Ils restent inchangés. La fixture ne reproduit pas GoTrue, les
triggers métier, les autres schémas ni les références sans clé étrangère.
Même en cas de succès de ce futur test PostgreSQL, le catalogue cible et
l’environnement Supabase complet devront être vérifiés avant une utilisation.
