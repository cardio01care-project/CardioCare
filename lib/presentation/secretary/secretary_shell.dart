import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/local/local_db.dart';
import '../../data/models.dart';
import '../../data/secretary_store.dart';
import '../../state/app_state.dart';
import '../login/commun/mot_de_passe_oublie.dart';
import 'admin_alerts_screen.dart';
import 'association_requests_screen.dart';
import 'patients_list_screen.dart';
import 'secretary_dashboard.dart';
import 'secretary_widgets.dart';
import 'secretary_display_preferences_screen.dart';

/// Espace « Assistant médical » (données d'exemple pour l'instant).
/// Aucune fonction médicale ni de rendez-vous dans cet espace.
class SecretaryShell extends StatefulWidget {
  const SecretaryShell({super.key});
  @override
  State<SecretaryShell> createState() => SecretaryShellState();
}

class SecretaryShellState extends State<SecretaryShell> {
  int _i = 0;
  void go(int i) => setState(() => _i = i);

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
        create: (c) => SecretaryStore(
          db: c.read<LocalDb>(),
          userId: c.read<AppState>().user!.id,
          seedDemo: kDebugMode,
        )..load(),
        child: _scaffold(),
      );

  Widget _scaffold() => GScaffold(
        body: IndexedStack(index: _i, children: [
          SecretaryDashboard(onNavigate: go),
          const SecretaryPatientsScreen(),
          const AssociationRequestsScreen(),
          const AdminAlertsScreen(),
          const SecretaryProfileScreen(),
        ]),
        bottom: NavigationBar(
          selectedIndex: _i,
          onDestinationSelected: go,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Accueil'),
            NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Patients'),
            NavigationDestination(icon: Icon(Icons.link_outlined), selectedIcon: Icon(Icons.link_rounded), label: 'Demandes'),
            NavigationDestination(icon: Icon(Icons.notifications_none_rounded), selectedIcon: Icon(Icons.notifications_rounded), label: 'Alertes'),
            NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Profil'),
          ],
        ),
      );
}

/// Profil : informations, notifications, sécurité, déconnexion.
class SecretaryProfileScreen extends StatefulWidget {
  const SecretaryProfileScreen({super.key});
  @override
  State<SecretaryProfileScreen> createState() => _ProfileState();
}

class _ProfileState extends State<SecretaryProfileScreen> {
  bool _notifs = true;

  @override
  Widget build(BuildContext context) {
    final u = context.watch<AppState>().user!;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const SecTitle('Mon profil', 'Compte et paramètres'),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
                colors: [SecColors.deep, SecColors.mid],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight)),
        child: Row(children: [
          ProfileAvatar(u.id, u.name, radius: 30),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(u.name,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900)),
                Text('Assistant médical',
                    style: TextStyle(
                        color: Colors.white.withOpacity(.85),
                        fontWeight: FontWeight.w600)),
              ])),
        ]),
      ),
      const SizedBox(height: 16),
      SecCard(
        child: Column(children: [
          ListTile(
            leading: const IconBadge(Icons.person_outline_rounded, C.teal, size: 40),
            title: const Text('Informations du compte'),
            subtitle: Text(u.name),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const SecretaryAccountScreen())),
          ),
          const Divider(height: 1),
          SwitchListTile(
            secondary: const IconBadge(Icons.notifications_none_rounded, C.warn, size: 40),
            title: const Text('Notifications & rappels'),
            value: _notifs,
            onChanged: (v) => setState(() => _notifs = v),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const IconBadge(Icons.palette_outlined, C.purple, size: 40),
            title: const Text('Préférences d’affichage'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const SecretaryDisplayPreferencesScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const IconBadge(Icons.lock_outline_rounded, C.blue, size: 40),
            title: const Text('Sécurité (mot de passe)'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    const PasswordResetScreen(role: Role.secretary))),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const IconBadge(Icons.info_outline_rounded, C.muted, size: 40),
            title: const Text('À propos de CardioCare'),
            subtitle: const Text('Projet pédagogique, non dispositif médical'),
            onTap: () => showDialog(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Avertissement'),
                content: const DisclaimerNote(),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Compris')),
                ],
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            foregroundColor: C.crit, side: const BorderSide(color: C.crit)),
        icon: const Icon(Icons.logout_rounded),
        label: const Text('Se déconnecter'),
        onPressed: () => context.read<AppState>().signOut(),
      ),
    ]);
  }
}

/// Informations du compte (lecture seule).
class SecretaryAccountScreen extends StatelessWidget {
  const SecretaryAccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final u = context.watch<AppState>().user!;
    Widget row(IconData i, String k, String v) => ListTile(
        leading: IconBadge(i, C.teal, size: 40),
        title: Text(k, style: const TextStyle(color: C.muted, fontSize: 13)),
        subtitle: Text(v,
            style: const TextStyle(
                color: C.ink, fontSize: 15.5, fontWeight: FontWeight.w700)));
    return GScaffold(
      title: 'Informations du compte',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(child: ProfileAvatar(u.id, u.name, radius: 40)),
        const SizedBox(height: 16),
        SecCard(
          child: Column(children: [
            row(Icons.badge_outlined, 'Nom', u.name),
            const Divider(height: 1),
            row(Icons.headset_mic_outlined, 'Rôle', 'Assistant médical'),
            const Divider(height: 1),
            row(Icons.medical_services_outlined, 'Médecin rattaché',
                'Dr Bennani (exemple)'),
          ]),
        ),
        const SizedBox(height: 12),
        const Text(
            'Ces informations sont définies par votre médecin lors de la création du compte.',
            style: TextStyle(color: C.muted, fontSize: 12)),
      ]),
    );
  }
}
