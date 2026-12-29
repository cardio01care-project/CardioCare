import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:async';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/local/local_db.dart';
import '../../data/models.dart';
import '../../data/secretary_store.dart';
import '../../data/auth/patient_onboarding_api.dart';
import '../../state/app_state.dart';
import '../login/commun/change_password_screen.dart';
import 'association_requests_screen.dart';
import 'patients_list_screen.dart';
import 'secretary_alerts_screen.dart';
import 'secretary_dashboard.dart';
import 'secretary_widgets.dart';
import 'secretary_display_preferences_screen.dart';

/// Espace « Assistant médical ».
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
        create: (c) {
          final state = c.read<AppState>();
          final actor = state.user!;
          final version = state.permissionsVersion;
          final generation = state.authorizedGeneration;

          final store = SecretaryStore(
            db: c.read<LocalDb>(),
            userId: actor.id,
          );

          if (version == null || generation == null) return store;
          final client = c.read<SupabaseClient?>();

          bool current() =>
              state.user?.id == actor.id &&
              state.user?.role == Role.secretary &&
              state.permissionsVersion == version &&
              state.authorizedGeneration == generation;

          unawaited(store.startOfficialPatients(
            reads: state.medicalReads(c.read<LocalDb>()),
            current: current,
            offline: () => state.isOfflineAuthorized,
            fetchRequests: () async => client!.rpc('cardio_secretary_association_requests')
                .timeout(const Duration(seconds: 15)),
            approveRequest: !associatedPatientCloudEnabled ? null : (requestId) async {
              if (!current() || client == null || state.isOfflineAuthorized) {
                throw StateError('Connexion requise.');
              }
              final allowed = await state.canSync(actor.id, version);
              if (!allowed ||
                  !current() ||
                  state.isOfflineAuthorized ||
                  client.auth.currentUser?.id != actor.id) {
                throw StateError('Autorisation invalide.');
              }
              await PatientOnboardingApi(client)
                  .approvePatient(requestId)
                  .timeout(const Duration(seconds: 15));
            },
            fetch: () async => client!.rpc('cardio_secretary_patients')
                .timeout(const Duration(seconds: 15)),
          ));

          return store;
        },
        child: _scaffold(),
      );

  Widget _scaffold() => GScaffold(
        body: IndexedStack(index: _i, children: [
          SecretaryDashboard(onNavigate: go),
          const SecretaryPatientsScreen(),
          const AssociationRequestsScreen(),
          _i == 3 ? const SecretaryAlertsScreen() : const SizedBox.shrink(),
          const SecretaryProfileScreen(),
        ]),
        bottom: NavigationBar(
          selectedIndex: _i,
          onDestinationSelected: go,
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Accueil'),
            NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups_rounded),
                label: 'Patients'),
            NavigationDestination(
                icon: Icon(Icons.link_outlined),
                selectedIcon: Icon(Icons.link_rounded),
                label: 'Demandes'),
            NavigationDestination(
                icon: Icon(Icons.notifications_none_rounded),
                selectedIcon: Icon(Icons.notifications_rounded),
                label: 'Alertes'),
            NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Profil'),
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
            leading:
                const IconBadge(Icons.person_outline_rounded, C.teal, size: 40),
            title: const Text('Informations du compte'),
            subtitle: Text(u.name),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const SecretaryAccountScreen())),
          ),
          const Divider(height: 1),
          SwitchListTile(
            secondary: const IconBadge(Icons.notifications_none_rounded, C.warn,
                size: 40),
            title: const Text('Notifications & rappels'),
            value: _notifs,
            onChanged: (v) => setState(() => _notifs = v),
          ),
          const Divider(height: 1),
          ListTile(
            leading:
                const IconBadge(Icons.palette_outlined, C.purple, size: 40),
            title: const Text('Préférences d’affichage'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const SecretaryDisplayPreferencesScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading:
                const IconBadge(Icons.lock_outline_rounded, C.blue, size: 40),
            title: const Text('Sécurité (mot de passe)'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    const ChangePasswordScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading:
                const IconBadge(Icons.info_outline_rounded, C.muted, size: 40),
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
class SecretaryAccountScreen extends StatefulWidget {
  const SecretaryAccountScreen({super.key});

  @override
  State<SecretaryAccountScreen> createState() => _SecretaryAccountScreenState();
}

class _SecretaryAccountScreenState extends State<SecretaryAccountScreen> {
  late final Future<String> _doctor;

  @override
  void initState() {
    super.initState();
    _doctor = _loadDoctor();
  }

  Future<String> _loadDoctor() async {
    final state = context.read<AppState>();
    final client = context.read<SupabaseClient?>();
    final actor = state.user?.id;
    final generation = state.authorizedGeneration;
    final version = state.permissionsVersion;
    if (client == null || actor == null || generation == null || version == null) {
      return 'Non disponible';
    }
    bool current() => mounted && !state.isOfflineAuthorized &&
        state.user?.id == actor && state.user?.role == Role.secretary &&
        state.authorizedGeneration == generation &&
        state.permissionsVersion == version && client.auth.currentUser?.id == actor;
    if (!current()) return 'Non disponible';
    final rows = await client.rpc('cardio_secretary_my_doctor')
        .timeout(const Duration(seconds: 15));
    if (!current() || rows is! List) return 'Non disponible';
    if (rows.isEmpty) return 'Aucun médecin rattaché';
    final name = rows.single['name'];
    return name is String && name.trim().isNotEmpty ? name : 'Non disponible';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final u = state.user;
    if (u == null || u.role != Role.secretary) return const SizedBox.shrink();
    Widget row(IconData i, String k, String v) => ListTile(
        leading: IconBadge(i, C.teal, size: 40),
        title: Text(k, style: const TextStyle(color: C.muted, fontSize: 13)),
        subtitle: Text(v,
            style: const TextStyle(
                fontSize: 15.5, fontWeight: FontWeight.w700)));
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
            FutureBuilder<String>(
              future: _doctor,
              builder: (_, snapshot) => row(
                Icons.medical_services_outlined,
                'Médecin rattaché',
                state.isOfflineAuthorized || snapshot.hasError
                    ? 'Non disponible'
                    : snapshot.data ?? 'Chargement…',
              ),
            ),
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
