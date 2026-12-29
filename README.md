# CardioCare : front Flutter (projet pédagogique)

> Projet pédagogique. N'est pas un dispositif médical.

## Lancer Android avec CardioCare-Test

Après clonage, exécutez `flutter pub get` à la racine du projet.
Le flavor Android par défaut est `production`. En mode debug, les deux
lancements utilisent `config/env.test.json`. Ce fichier local est ignoré par Git. S’il manque,
copiez `config/env.test.example.json` vers ce chemin. Remplacez les deux valeurs
fictives par celles de CardioCare-Test dans **Supabase → Project Settings → API**.
Si la CLI Supabase est liée, l’URL doit correspondre au projet lié.
Ne mettez jamais de mot de passe, de clé privée ou de clé `service_role` dans ce fichier.

- **Terminal** — Depuis la racine du projet, tapez `flutter run`.
- **VS Code** — Sélectionnez l’appareil Android puis cliquez sur **Run** au-dessus de `main()` dans `lib/main.dart`, ou appuyez sur F5.

Gradle valide et inclut la configuration publique uniquement dans l’APK de débogage.
Les paramètres explicites de VS Code restent prioritaires. Le script `./run_test.ps1`
reste facultatif et son option `-CheckOnly` permet de vérifier le fichier.

| Paramètre | Rôle et valeur par défaut |
|---|---|
| `SUPABASE_URL` | URL HTTPS du projet, obligatoire. |
| `SUPABASE_PUBLISHABLE_KEY` | Clé publique `sb_publishable_…`, obligatoire. |
| `PATIENT_ASSOCIATION_ENABLED` | Activation du patient associé, `true` par défaut. |
| `CARDIOCARE_ENABLE_SECRETARY_EMAIL_V2` | Création et activation de l’assistant par e-mail, `true` par défaut. |
| `OFFLINE_PUBLIC_KEY_B64` | Clé publique RSA au format PEM SPKI encodée en Base64, vide par défaut. |
| `OFFLINE_ISSUER` | Émetteur attendu des autorisations signées, vide par défaut. |

Les deux paramètres hors ligne restent volontairement vides pour ce profil.
Renseignez-les ensemble uniquement si le serveur émet les autorisations correspondantes.
Une valeur seule bloque le démarrage. Pour désactiver explicitement une activation,
utilisez `false`. Après toute modification, arrêtez puis relancez l’application.

### Validation Flutter

```powershell
flutter analyze --no-pub
$testsLocaux = Get-ChildItem test -Recurse -File -Filter '*_test.dart' |
  Where-Object { $_.Name -notlike '*_real_integration_test.dart' } |
  Select-Object -ExpandProperty FullName
flutter test --no-pub @testsLocaux
```

### Mot de passe oublié

Le bouton ouvre directement la récupération par e-mail. L’option **Utiliser mon code de secours** permet aussi de récupérer le compte sans e-mail. À la première connexion après activation, chaque patient ou médecin peut copier sa clé. Le profil permet de la remplacer. Après une récupération avec la clé, la nouvelle clé remplace l’ancienne. Après cinq clés incorrectes, la vérification est suspendue pendant une heure.

L’option de secours dépend de la migration de récupération et de la fonction
Edge `reset-with-code` déjà disponibles sur le backend de test.

La fonction publique vérifie la clé avant de modifier le mot de passe. La génération depuis le profil exige une session authentifiée. Le parcours par e-mail reste accessible aux utilisateurs sans clé.

Dans **Supabase → Authentication → Email Templates → Reset Password**, utilisez **Votre code CardioCare** comme objet et copiez le contenu de `supabase/templates/recovery.html` dans le corps du message. Enregistrez le modèle. Dans les réglages du fournisseur Email, réglez **Email OTP Length** sur **8**. Configurez le serveur SMTP du projet pour envoyer les codes aux utilisateurs.

Depuis **Mot de passe oublié ?**, indiquez votre adresse, saisissez le code reçu puis confirmez un nouveau mot de passe d’au moins six caractères. Le renvoi du code est disponible après 60 secondes. Reconnectez-vous avec le rôle du compte.

### Configuration Android

Le dossier `android/` est déjà présent. Les variantes et la version Android
minimale sont définies dans `android/app/build.gradle.kts`. Les permissions
Internet et Bluetooth sont déclarées dans `android/app/src/main/AndroidManifest.xml`.

## Backend

Le flavor Android `production` utilise Supabase Online. L'application lit
`SUPABASE_URL` et `SUPABASE_PUBLISHABLE_KEY` au lancement. Floor et SQLite
conservent le cache autorisé et la file de synchronisation sur le téléphone.

## Structure
```
lib/core/          thème, widgets partagés, formats
lib/data/          modèles, API Supabase, stockage Floor/SQLite, source BLE
lib/domain/        analysis_engine (règles, Dart pur), monitor_controller
lib/state/         AppState (session)
lib/presentation/  auth/, patient/, doctor/
```

## Non inclus (à faire ensuite)
Collecte en arrière-plan (flutter_foreground_task), export PDF réel, position GPS (consentement séparé),
notes médecin sur alerte, stockage local hors-ligne des mesures, notifications push.

## Base locale (Floor + SQLite) et synchronisation

- `lib/data/local/floor/` : entités, DAO et base Floor (`app_database.dart`).
  Le fichier généré `app_database.g.dart` est produit par
  `dart run build_runner build` et doit être **commité**.
- Version 1 (sqflite d'origine) : `measurements`, `alerts`, `symptoms`.
  Version 2 (migration 1 → 2, sans perte) : `sec_patients`, `sec_requests`,
  `sec_alerts`, `sync_queue`, `cache_entries`.
- `lib/data/sync/` : `SyncService` envoie les lignes `pending`/`failed` du compte
  connecté ; une ligne n'est `synced` qu'après confirmation du serveur ; jamais
  de suppression avant confirmation ; renvoi idempotent (UUID du téléphone).
- Le serveur doit fournir les tables de `supabase/migrations/202612030001_sync_tables.sql`.
  Tant qu'elles n'existent pas, tout reste `pending` sur le téléphone.
- La session Supabase est stockée dans `flutter_secure_storage`.
- Mots de passe : jamais stockés dans SQLite.
- Chiffrement SQLite (SQLCipher) : non activé, compatibilité avec Floor à valider.

### Actions du médecin (hors ligne)

`setThresholds` et `updateAlert` écrivent toujours d'abord dans `sync_queue`
(genres `doctor.thresholds.set`, `doctor.alert.update`), avec ou sans Internet :
le médecin voit le changement tout de suite. `patients()`/`alerts()`
superposent ensuite, à chaque lecture, les opérations pas encore confirmées
sur la liste relue du serveur (ou du cache hors ligne) — voir
`LocalFirstApi._applyPendingThresholds`/`_applyPendingAlertEdits`. Idempotent :
rejouer la même valeur une fois le serveur à jour ne change rien.

`acceptPatientCode` reste différent : le code doit être validé par le serveur
(impossible de deviner hors ligne le patient réel). L'appel est tenté en
ligne d'abord ; s'il échoue pour une raison réseau, il est mis en file
(`doctor.patient.accept`) et `PendingSyncException` est levée pour que
l'écran l'affiche comme une confirmation (« sera traité au retour de la
connexion »), pas comme une erreur.

Comme pour la secrétaire, ces trois genres d'opérations n'ont pas encore de
gestionnaire (`SyncService.handlers`) : elles restent en file tant qu'aucun
endpoint serveur ne les traite — voir le cahier des charges envoyé au
développeur backend.
