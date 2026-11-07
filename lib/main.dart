import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'core/theme.dart';
import 'data/api.dart';
import 'data/mock_api.dart';
import 'data/models.dart';
import 'domain/monitor_controller.dart';
import 'presentation/auth/auth_screen.dart';
import 'presentation/doctor/doctor_shell.dart';
import 'presentation/patient/patient_shell.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  Intl.defaultLocale = 'fr_FR';
  // Pour brancher le vrai backend : remplacer MockApi() par votre implémentation de CardioApi.
  final CardioApi api = MockApi();
  runApp(MultiProvider(
    providers: [
      Provider<CardioApi>.value(value: api),
      ChangeNotifierProvider(create: (_) => AppState(api)),
      ChangeNotifierProvider(create: (_) => MonitorController(api)),
    ],
    child: const CardioCareApp(),
  ));
}

class CardioCareApp extends StatelessWidget {
  const CardioCareApp({super.key});
  @override
  Widget build(BuildContext context) {
    final user = context.watch<AppState>().user;
    final isDoctor = user?.role == Role.doctor;
    return MaterialApp(
      title: 'CardioCare',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(isDoctor ? C.purple : C.red),
      locale: const Locale('fr', 'FR'),
      supportedLocales: const [Locale('fr', 'FR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: user == null ? const AuthScreen() : (isDoctor ? const DoctorShell() : const PatientShell()),
    );
  }
}
