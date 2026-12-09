# CardioCare : front Flutter (projet pédagogique)

> N'est pas un dispositif médical. Données de démonstration entièrement fictives.

## Lancer
```bash
flutter create . --platforms=android --org com.cardiocare   # génère le dossier android/ (une seule fois)
flutter pub get
flutter run
flutter test
```
Choisissez **Patient** ou **Médecin**, créez votre compte et confirmez votre adresse par e-mail. Reconnectez-vous avec ce rôle. Le projet Supabase est configuré dans l’application. Pour utiliser un autre projet, passez `--dart-define=SUPABASE_URL=...` et `--dart-define=SUPABASE_PUBLISHABLE_KEY=...` à `flutter run`. Le rôle choisi sert à ouvrir l’espace pédagogique correspondant. Les données de suivi restent simulées en mémoire.

### Mot de passe oublié

Le bouton ouvre directement la récupération par e-mail. L’option **Utiliser mon code de secours** permet aussi de récupérer le compte sans e-mail. À la première connexion après activation, chaque patient ou médecin peut copier sa clé. Le profil permet de la remplacer. Après une récupération avec la clé, la nouvelle clé remplace l’ancienne. Après cinq clés incorrectes, la vérification est suspendue pendant une heure.

Pour activer l’option de secours dans Supabase, exécutez `supabase/migrations/202611120001_recovery_keys.sql` dans le SQL Editor du projet, puis déployez la fonction depuis ce dossier :

```bash
supabase functions deploy reset-with-code --no-verify-jwt --project-ref exmucforycvmioqbapky
```

La fonction publique vérifie la clé avant de modifier le mot de passe. La génération depuis le profil exige une session authentifiée. Le parcours par e-mail reste accessible aux utilisateurs sans clé.

Dans **Supabase → Authentication → Email Templates → Reset Password**, utilisez **Votre code CardioCare** comme objet et copiez le contenu de `supabase/templates/recovery.html` dans le corps du message. Enregistrez le modèle. Dans les réglages du fournisseur Email, réglez **Email OTP Length** sur **8**. Configurez le serveur SMTP du projet pour envoyer les codes aux utilisateurs.

Depuis **Mot de passe oublié ?**, indiquez votre adresse, saisissez le code reçu puis confirmez un nouveau mot de passe d’au moins six caractères. Le renvoi du code est disponible après 60 secondes. Reconnectez-vous avec le rôle du compte.

### Android : à ajouter après `flutter create`
`android/app/build.gradle` : `minSdkVersion 26` (Android 8+).
`android/app/src/main/AndroidManifest.xml`, avant `<application>` :
```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation"/>
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30"/>
<uses-feature android:name="android.hardware.bluetooth_le" android:required="false"/>
```

## Démo sans capteur
Patient > Accueil > carte « Capteur » > **Mode simulation** > scénario *Tachycardie* : après 30 s, l'alerte se déclenche
et l'écran « Alerte cardiaque » s'ouvre.

## Brancher le backend
Tout passe par `lib/data/api.dart` (interface `CardioApi`). Le développeur backend écrit `class XxxApi implements CardioApi`
et remplace `MockApi()` dans `lib/main.dart`. Points d'attention :
- `changes` : flux à alimenter avec le temps réel (nouvelle alerte, changement de statut, seuils).
- `sendAlert` doit lever une exception si l'envoi échoue : le front affiche « alerte non transmise » et réessaie (en mémoire ; persistance hors-ligne à prévoir côté données).
- Notifications push (FCM) : non incluses ici (côté backend + `firebase_messaging` à ajouter).
- Aucune donnée de santé dans le texte des notifications (ex. « Nouvelle alerte pour un patient »).

## Structure
```
lib/core/          thème, widgets partagés, formats
lib/data/          models, api (contrat), mock_api, heart_rate_source (BLE + simulation)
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
