# T04-F — Purge administrative de comptes fictifs

Ces scripts restent hors du dossier des migrations. Les deux listes d’UUID sont
vides dans le dépôt. Leur utilisation réelle exige une validation explicite.
Utiliser exclusivement une base Supabase locale jetable pour la première
validation. Ne copier aucun UUID de compte existant dans la liste de test.

## Lecture et décision

1. Dans une copie de travail de `preview_test_auth_user_purge.sql`, remplacer
   `ARRAY[]::uuid[]` par la liste exacte des UUID fictifs approuvés, sous la
   forme `ARRAY['<UUID fictif>'::uuid]`. Exécuter le script complet en lecture
   seule avec un rôle d’administration qui voit toutes les lignes. Si RLS
   filtre la lecture, le script doit échouer.
2. Examiner **toutes** les lignes retournées pour chaque UUID. Seule une ligne
   **SUPPRESSION ÉLIGIBLE**, avec `eligible = true`, autorise la suite.
   **DÉPENDANCE À EXAMINER** et **CONTRAINTE NON IDENTIFIÉE** sont toujours
   bloquantes. Un résultat partiel ou une erreur d’accès est un refus.
3. Après validation, reporter les mêmes UUID dans la constante `ids` d’une
   copie de travail de `purge_test_auth_users.sql`. Soumettre le fichier
   entier dans une seule connexion dédiée. Avec `psql`, utiliser
   `-X -v ON_ERROR_STOP=1` et une connexion locale explicitement désignée.
   La purge refait tous les contrôles sous verrou avant toute écriture. En
   session interactive, une erreur exige la sortie de la transaction avec
   `ROLLBACK` avant toute autre opération.

## Politique conservatrice

L’opérateur doit attester que chaque UUID représente un compte fictif jamais
activé. Le contrôle SQL exige de plus un compte Auth sans confirmation
d’e-mail ni connexion enregistrée, avec un rôle Patient inactif
en version de permissions 1. Ces marqueurs ne reconstruisent pas un historique
qui aurait été effacé ou modifié hors du parcours normal. La présence d’un
dossier autonome, d’un onboarding, d’une demande, de credentials ou d’un
staging refuse la purge. Les liens Assistant–Médecin et Patient–Médecin sont
protégés même inactifs, y compris la provenance de l’approbateur. Le courriel
sert uniquement à repérer un staging sans FK vers le Patient. La sélection des
comptes repose exclusivement sur les UUID.

Toute ligne de mesures, alertes ou symptômes bloque la purge. Les compteurs
techniques de synchronisation et les données de récupération bloquent également
cette version, même si leur FK autorise une cascade. La seule suppression
autorisée est celle des deux lignes vérifiées dans `account_roles` et
`auth.users`. Si une référence protégée apparaît, soumettre le rapport à
l’administrateur pour décision explicite. Ces scripts ne proposent aucun
nettoyage des lignes protégées.

## Catalogue et transaction

Le catalogue est parcouru récursivement depuis `auth.users`. La liste attendue
contient les neuf FK directes et les onze FK indirectes du schéma applicatif
local. Une contrainte absente, nouvelle, non validée ou de forme différente
bloque l’opération. Une relation applicative non classée dans `public` ou
`private`, un trigger applicatif de suppression, une règle ou de l’héritage
sur le graphe provoquent un refus. Les références métier dans d’autres schémas
qui n’ont pas de FK ne peuvent pas être découvertes automatiquement. Valider
aussi les éventuels usages Auth/Storage et l’historique avant toute utilisation.

Le relevé CardioCare-Test de 19 FK directes laisse dix références directes à
réconcilier avec le catalogue réel. Elles peuvent venir de composants Supabase
ou de changements absents des migrations locales. Leur provenance et leur
innocuité ne sont pas établies. Tant que le catalogue diffère, le script refuse
tout le lot, même si les tables concernées ne contiennent aucune ligne cible.

La purge prend des verrous de table `SHARE ROW EXCLUSIVE` sur les tables du
contrat avant de lire les dépendances. Cela bloque les écritures concurrentes
dans ce périmètre. Éviter aussi le DDL concurrent et réserver un créneau sans
activité. La vérification finale contrôle les comptes, les rôles et les
références par UUID. Toute exception, y compris un échec de contrainte différée
ou un nombre de lignes inattendu, annule le lot. Les scripts ne changent ni
les FK, ni les règles RLS, ni les données de SQLite/Floor.

## Validation

Préparer des fixtures isolées pour la liste vide, l’UUID inexistant, le compte
fictif sans dépendance, les mesures, les alertes, les deux types d’associations,
l’onboarding et une FK inconnue. Vérifier ensuite le refus de tout un lot
contenant un seul compte inéligible. Injecter une erreur après la première
suppression avec une fixture locale et vérifier le rollback des deux tables,
l’absence de références orphelines et la survie d’un compte témoin.

Vérifications réalisées ici : rapprochement des migrations, contrôle statique
de la liste vide, de l’ordre des gardes, des commandes SQL et du périmètre Git.
Les scénarios PostgreSQL restent à exécuter, aucun résultat d’exécution n’est
revendiqué et aucun compte existant n’a été utilisé.
