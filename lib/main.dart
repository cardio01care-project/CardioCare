import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/theme.dart';
import 'data/api.dart';
import 'data/auth/secure_local_storage.dart';
import 'data/local/local_db.dart';
import 'data/local/local_store.dart';
import 'data/sync/supabase_remote_sync.dart';
import 'data/sync/sync_service.dart';
import 'data/local/memory_local_store.dart';
import 'data/local/open_local_store.dart';
import 'data/mock_api.dart';
import 'data/repositories/local_first_api.dart';
import 'data/models.dart';
import 'domain/monitor_controller.dart';
import 'presentation/login/connexion.dart';
import 'presentation/login/commun/mot_de_passe_oublie.dart';
import 'presentation/doctor/doctor_shell.dart';
import 'presentation/patient/patient_shell.dart';
import 'presentation/secretary/secretary_shell.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  Intl.defaultLocale = 'fr_FR';

  const url = String.fromEnvironment('SUPABASE_URL',
      defaultValue: 'https://exmucforycvmioqbapky.supabase.co');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY',
      defaultValue: 'sb_publishable_BoCB_TSGDCx__5oeHsjHdw_OAwL3mQz');
  GoTrueClient? auth;
  if (url.isNotEmpty && key.isNotEmpty) {
    // Session stockée dans le coffre sécurisé (Keystore / Keychain), pas en clair.
    final supabase = await Supabase.initialize(
        url: url,
        publishableKey: key,
        authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()));
    auth = supabase.client.auth;
  }
  final localStore = await openLocalStore();
  runApp(CardioCareApp(
      auth: auth,
      client: auth == null ? null : Supabase.instance.client,
      localStore: localStore));
}

class CardioCareApp extends StatelessWidget {
  const CardioCareApp(
      {super.key, this.auth, this.client, this.localStore});
  final SupabaseClient? client;
  final GoTrueClient? auth;

  /// Base locale (SQLite). Si elle n'est pas fournie (tests), une base en
  /// mémoire est utilisée.
  final LocalDb? localStore;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
        create: (_) => AppState(auth),
        child: Provider<SupabaseClient?>.value(
            value: client,
            child: Provider<LocalDb>(
                create: (_) => localStore ?? MemoryLocalStore(),
                child: ProxyProvider<LocalDb, LocalStore>(
                    update: (_, db, __) => db,
                    child: const _SessionApp()))));
      
}

class _SessionApp extends StatelessWidget {
  const _SessionApp();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    return MultiProvider(
        key: ValueKey(
            (user?.id, state.recoveringPassword, state.recoveryLinkFailed)),
        providers: [
          Provider<CardioApi>(
            create: (c) {
              final db = c.read<LocalDb>();
              final api = LocalFirstApi(
                inner: MockApi(user),
                store: db,
                db: db,
                userId: user?.id,
                ownPatientId: user?.role == Role.patient ? user!.id : null,
                ownPatientName: user?.name ?? '',
              )..start();
              // Synchronisation vers Supabase : seulement pour un vrai compte
              // connecté (pas l'aperçu sans compte).
              final client = c.read<SupabaseClient?>();
              if (client != null &&
                  user != null &&
                  !user.id.startsWith('demo-')) {
                api.attachSync(SyncService(
                  db: db,
                  remote: SupabaseRemoteSync(client),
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
          ChangeNotifierProvider(
              create: (c) => MonitorController(c.read<CardioApi>())),
        ],
        child: MaterialApp(
          title: 'CardioCare',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(accentFor(user?.role)),
          locale: const Locale('fr', 'FR'),
          supportedLocales: const [Locale('fr', 'FR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: state.recoveryLinkFailed
              ? const PasswordResetScreen(invalidLink: true)
              : state.recoveringPassword
                  ? const PasswordResetScreen(recovery: true)
                  : user == null
                      ? const LoginScreen()
                      : switch (user.role) {
                          Role.doctor => const DoctorShell(),
                          Role.secretary => const SecretaryShell(),
                          Role.patient => const PatientShell(),
                        },
        ));
  }
}
