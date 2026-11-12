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

Dans **Supabase → Authentication → URL Configuration → Redirect URLs**, ajoutez `cardiocare://reset-password` pour Android et iOS. Pour la version web, ajoutez aussi l’URL exacte où la page de connexion est hébergée. Si vous avez personnalisé le modèle d’e-mail **Reset Password**, son bouton doit utiliser `{{ .ConfirmationURL }}`.

Depuis la connexion patient ou médecin, touchez **Mot de passe oublié ?**, saisissez l’adresse du compte et ouvrez le lien sur l’appareil qui a fait la demande (dans le même navigateur pour le web). Confirmez le nouveau mot de passe, puis touchez **Se reconnecter** et choisissez le rôle du compte.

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
