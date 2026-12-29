import 'package:flutter/material.dart';
import '../../core/widgets.dart';
import 'alerts_screen.dart';
import 'dashboard_screen.dart';
import 'doctor_profile_screen.dart';
import 'patients_screen.dart';
import 'report_screen.dart';

class DoctorShell extends StatefulWidget {
  const DoctorShell({super.key});
  @override
  State<DoctorShell> createState() => DoctorShellState();
}

class DoctorShellState extends State<DoctorShell> {
  int _i = 0;
  void go(int i) => setState(() => _i = i);

  @override
  Widget build(BuildContext context) => GScaffold(
        body: IndexedStack(index: _i, children: [
          TickerMode(enabled: _i == 0, child: DashboardScreen(onNavigate: go)),
          const PatientsScreen(),
          TickerMode(enabled: _i == 2, child: const AlertsScreen()),
          const ReportsTab(),
          const DoctorProfileScreen(),
        ]),
        bottom: NavigationBar(
          selectedIndex: _i,
          onDestinationSelected: go,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Accueil'),
            NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Patients'),
            NavigationDestination(icon: Icon(Icons.notifications_none_rounded), selectedIcon: Icon(Icons.notifications_rounded), label: 'Alertes'),
            NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart_rounded), label: 'Rapports'),
            NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Profil'),
          ],
        ),
      );
}
