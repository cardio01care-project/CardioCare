
import 'dart:convert';

import 'data/sync/medical_remote_pull.dart';
import 'data/local/floor/floor_local_store.dart';
import 'data/auth/offline_grant_config.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/app_config.dart';
import 'core/theme.dart';
import 'data/api.dart';
import 'data/auth/secure_local_storage.dart';
import 'data/auth/offline_grant_service.dart';
import 'data/local/local_db.dart';
import 'data/local/local_store.dart';
import 'data/sync/supabase_remote_sync.dart';
import 'data/sync/sync_service.dart';
import 'data/local/open_local_store.dart';
import 'data/supabase_api.dart';
import 'data/repositories/local_first_api.dart';
import 'data/models.dart';
import 'domain/doctor_alerts_controller.dart';
import 'domain/monitor_controller.dart';
import 'presentation/login/connexion.dart';
import 'presentation/login/commun/mot_de_passe_oublie.dart';
import 'presentation/doctor/doctor_shell.dart';
import 'presentation/patient/complete_profile_screen.dart';
import 'presentation/secretary/secretary_shell.dart';
import 'state/app_state.dart';
import 'state/display_theme.dart';

class CardioCareBackendConfig {
  const CardioCareBackendConfig({
    required this.url,
    required this.publishableKey,
  });
  final String url, publishableKey;
}

CardioCareBackendConfig validateBackendConfig({
  required String url,
  required String publishableKey,
}) {
  final parsedUrl = Uri.tryParse(url);
  if (url.isEmpty ||
      url != url.trim() ||
      publishableKey.trim().isEmpty ||
      publishableKey != publishableKey.trim() ||
      parsedUrl == null ||
      parsedUrl.scheme != 'https' ||
      const {'localhost', '127.0.0.1', '10.0.2.2', '::1'}.contains(parsedUrl.host) ||
      !_isPublicBackendKey(publishableKey) ||
      !parsedUrl.hasAuthority ||
      parsedUrl.host.isEmpty ||
      parsedUrl.userInfo.isNotEmpty ||
      parsedUrl.query.isNotEmpty ||
      parsedUrl.fragment.isNotEmpty ||
      (parsedUrl.path.isNotEmpty && parsedUrl.path != '/')) {
    throw StateError(
      'Configuration Supabase absente ou invalide : URL et clé publique explicites requises.',
    );
  }
  return CardioCareBackendConfig(url: url, publishableKey: publishableKey);
}
bool _isPublicBackendKey(String key) {
  if (RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(key)) return true;
  final parts = key.split('.');
  if (parts.length != 3 || parts.any((part) => part.isEmpty)) return false;
  try {
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    return claims is Map && claims['role'] == 'anon';
  } on FormatException {
    return false;
  }
}

Future<T> initializeConfiguredBackend<T>({
  required String url,
  required String publishableKey,
  required Future<T> Function(String url, String publishableKey) initialize,
}) async {
  final config = validateBackendConfig(url: url, publishableKey: publishableKey);
  return initialize(config.url, config.publishableKey);
}

void _configurationError(String message) {
  debugPrint('CardioCare • $message');
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(body: SafeArea(child: Center(child: Text(message)))),
  ));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final AppConfig config;
  try {
    config = await AppConfig.initialize(
      androidDebug: kDebugMode && !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
      loadAsset: rootBundle.loadString,
    );
    config.validate(warn: (message) => debugPrint('CardioCare • Attention • $message'));
    validateBackendConfig(url: config.url, publishableKey: config.publishableKey);
  } on StateError catch (error) {
    _configurationError(error.message);
    return;
  }

  await initializeDateFormatting('fr_FR');
  Intl.defaultLocale = 'fr_FR';
  final client = await initializeConfiguredBackend(
    url: config.url, publishableKey: config.publishableKey,
    initialize: (url, key) async => (await Supabase.initialize(
      url: url, publishableKey: key,
      authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
    )).client,
  );
  final OfflineGrantService? offlineGrants;
  try {
    offlineGrants = createOfflineGrantService(client);
  } catch (_) {
    _configurationError('Configuration hors ligne invalide. Vérifiez OFFLINE_PUBLIC_KEY_B64 et OFFLINE_ISSUER.');
    return;
  }
  if (kDebugMode) debugPrint(config.debugSummary);
  final displayPreferences = await SharedPreferences.getInstance();
  runApp(StorageGate(
    open: openLocalStore,
    ready: (store) => CardioCareApp(
      client: client, localStore: store, displayPreferences: displayPreferences,
      offlineGrants: offlineGrants,
    ),
  ));
}

class StorageGate extends StatefulWidget {
  const StorageGate({super.key, required this.open, required this.ready});
  final Future<LocalDb> Function() open;
  final Widget Function(LocalDb) ready;

  @override
  State<StorageGate> createState() => _StorageGateState();
}

class _StorageGateState extends State<StorageGate> {
  late Future<LocalDb> _opening = widget.open();

  @override
  Widget build(BuildContext context) => FutureBuilder<LocalDb>(
        future: _opening,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData) {
            return widget.ready(snapshot.requireData);
          }
          return MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                  body: SafeArea(
                      child: Center(
            child: snapshot.connectionState != ConnectionState.done
                ? const CircularProgressIndicator()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text(
                          'Stockage local indisponible. Les comptes réels sont bloqués pour éviter la perte de mesures et d’alertes. Vérifiez l’espace disponible et réessayez.'),
                      FilledButton(
                          onPressed: () {
                            final opening = widget.open();
                            setState(() {
                              _opening = opening;
                            });
                          },
                          child: const Text('Réessayer')),
                    ])),
          ))));
        },
      );
}

class CardioCareApp extends StatelessWidget {
  const CardioCareApp(
      {super.key, this.auth, this.client, this.localStore, this.offlineGrants,
      this.displayPreferences});
  final SharedPreferences? displayPreferences;
  final SupabaseClient? client;
  final GoTrueClient? auth;
  final OfflineGrantService? offlineGrants;

  final LocalDb? localStore;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
      create: (_) => DisplayTheme(displayPreferences),
      child: ChangeNotifierProvider(
      create: (_) => AppState(client?.auth ?? auth,
          client: client, offlineGrants: offlineGrants),
      child: Provider<SupabaseClient?>.value(
          value: client,
          child: Provider<LocalDb?>.value(value: localStore, child: const _SessionApp()))));
}

class _SessionApp extends StatelessWidget {
  const _SessionApp();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final themeMode = context.select((DisplayTheme theme) => theme.mode);
    final user = state.user;
    final version = state.permissionsVersion;
    return MultiProvider(
        key: ValueKey((
          user?.id,
          user?.role,
          version,
          state.authorizedGeneration,
          state.recoveringPassword,
          state.recoveryLinkFailed
        )),
        providers: [
          if (context.read<LocalDb?>() case final LocalDb db) ...[
            Provider<LocalDb>.value(value: db),
            Provider<LocalStore>.value(value: db),
          ],
          Provider<CardioApi>(
            create: (c) {
              final db = c.read<LocalDb?>();
              final client = c.read<SupabaseClient?>();
              if (client == null || user == null || version == null || db == null) {
                throw const Unavailable();
              }
              final access = state.medicalReads(db);
              final api = LocalFirstApi(
                inner: SupabaseApi(client, access),
                store: db,
                db: db,
                userId: user.id,
                ownPatientId: user.role == Role.patient ? user.id : null,
                ownPatientName: user.name,
              )..start();
              // Synchronisation vers Supabase : seulement pour un vrai compte
              // connecté (pas l'aperçu sans compte).
              if (state.isOfflineAuthorized) {
                api.serverConnected = false;
              }
              if (!state.isOfflineAuthorized) {
                final generation = state.authorizedGeneration;

                bool currentSession() =>
                    identical(state.user, user) &&
                    state.permissionsVersion == version &&
                    state.authorizedGeneration == generation &&
                    !state.isOfflineAuthorized;

                final pull = user.role == Role.patient && db is FloorLocalStore
                    ? MedicalRemotePull(client, db)
                    : null;

                api.attachSync(SyncService(
                  db: db,
                  remote: SupabaseRemoteSync(client),
                  authorize: () async {
                    if (!currentSession()) return false;
                    await access.authorize();
                    return currentSession();
                  },
                  sessionIsCurrent: currentSession,
                  pullPatient: pull == null
                      ? null
                      : () => pull.pullPatient(
                            patientId: user.id,
                            permissionsVersion: version,
                            sessionIsCurrent: currentSession,
                            checkpoints: db,
                            checkpointScope: AppConfig.current.url,
                          ),
                  onAlertsChanged: api.notifyAlertSync,
                  userId: user.id,
                  onAvailabilityChanged: (v) => api.serverConnected = v,
                )..start());
              }
              return api;
            },
            dispose: (_, api) {
              if (api is LocalFirstApi) api.dispose();
            },
          ),
          if (user?.role == Role.doctor)
            ChangeNotifierProvider(
              create: (c) => DoctorAlertsController(
                  (c.read<CardioApi>() as LocalFirstApi).inner),
            ),
          ChangeNotifierProvider(
              create: (c) => MonitorController(c.read<CardioApi>())),
        ],
        child: MaterialApp(
          title: 'CardioCare',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(accentFor(user?.role)),
          darkTheme: buildTheme(accentFor(user?.role), brightness: Brightness.dark),
          themeMode: themeMode,
          locale: const Locale('fr', 'FR'),
          supportedLocales: const [Locale('fr', 'FR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: state.recoveryLinkFailed
              ? const PasswordResetScreen(invalidLink: true)
              : state.recoveringPassword
                  ? const PasswordResetScreen(recovery: true)
                  : switch (user?.role) {
                      Role.doctor => const DoctorShell(),
                      Role.secretary => const SecretaryShell(),
                      Role.patient => PatientProfileGate(patientId: user!.id),
                      null when state.restoringInitialSession => const Scaffold(
                          body: Center(
                            child: CircularProgressIndicator(
                              semanticsLabel: 'Vérification de la session',
                            ),
                          ),
                        ),
                      null => const LoginScreen(),
                    },
        ));
  }
}
