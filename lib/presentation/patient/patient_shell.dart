import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../state/app_state.dart';
import '../../domain/monitor_controller.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'patient_profile_screen.dart';
import 'symptoms_screen.dart';

class PatientShell extends StatefulWidget {
  const PatientShell({super.key});
  @override
  State<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends State<PatientShell> {
  int _i = 0;
  @override
  void initState() {
    super.initState();
    context.read<MonitorController>().init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshLink();
    });
  }

  void _refreshLink() =>
      context.read<AppState>().refreshLink(context.read<CardioApi>());

  @override
  Widget build(BuildContext context) => GScaffold(
        body: IndexedStack(index: _i, children: const [HomeScreen(), PatientHistoryScreen(), SymptomsScreen(), PatientProfileScreen()]),
        bottom: NavigationBar(
          selectedIndex: _i,
          onDestinationSelected: (v) {
            setState(() => _i = v);
            if (v == 3) _refreshLink();
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Accueil'),
            NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart_rounded), label: 'Historique'),
            NavigationDestination(icon: Icon(Icons.healing_outlined), selectedIcon: Icon(Icons.healing_rounded), label: 'Symptômes'),
            NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Profil'),
          ],
        ),
      );
}
