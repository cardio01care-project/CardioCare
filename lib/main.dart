import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/theme.dart';
import 'data/api.dart';
import 'data/mock_api.dart';
import 'data/models.dart';
import 'domain/monitor_controller.dart';
import 'presentation/login/connexion.dart';
import 'presentation/login/commun/mot_de_passe_oublie.dart';
import 'presentation/doctor/doctor_shell.dart';
import 'presentation/patient/patient_shell.dart';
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
    final supabase = await Supabase.initialize(url: url, publishableKey: key);
    auth = supabase.client.auth;
  }
  runApp(CardioCareApp(
      auth: auth, client: auth == null ? null : Supabase.instance.client));
}

class CardioCareApp extends StatelessWidget {
  const CardioCareApp({super.key, this.auth, this.client});
  final SupabaseClient? client;
  final GoTrueClient? auth;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
        create: (_) => AppState(auth),
        child: Provider<SupabaseClient?>.value(
            value: client, child: const _SessionApp()),
      );
}

class _SessionApp extends StatelessWidget {
  const _SessionApp();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    final isDoctor = user?.role == Role.doctor;
    return MultiProvider(
        key: ValueKey(
            (user?.id, state.recoveringPassword, state.recoveryLinkFailed)),
        providers: [
          Provider<CardioApi>(create: (_) => MockApi(user)),
          ChangeNotifierProvider(
              create: (c) => MonitorController(c.read<CardioApi>())),
        ],
        child: MaterialApp(
          title: 'CardioCare',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(isDoctor ? C.purple : C.red),
          locale: const Locale('fr', 'FR'),
          supportedLocales: const [Locale('fr', 'FR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: state.recoveryLinkFailed
              ? const PasswordResetScreen(invalidLink: true)
              : state.recoveringPassword
                  ? const PasswordResetScreen(recovery: true)
                  : user == null
                      ? const LoginScreen()
                      : isDoctor
                              ? const DoctorShell()
                              : const PatientShell(),
        ));
  }
}
