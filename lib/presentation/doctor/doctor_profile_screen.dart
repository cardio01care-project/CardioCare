import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/app_state.dart';
import 'create_secretary_screen.dart';
import 'link_patient_screen.dart';
import 'display_preferences_screen.dart';
import 'security_screen.dart';
import 'account_information_screen.dart';

class DoctorProfileScreen extends StatefulWidget {
  const DoctorProfileScreen({super.key});

  @override
  State<DoctorProfileScreen> createState() => _DoctorProfileScreenState();
}

class _DoctorProfileScreenState extends State<DoctorProfileScreen> {
  bool _push = true;

  @override
  Widget build(BuildContext context) {
    final u = context.watch<AppState>().user!;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Mon profil',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 14),
        Center(child: ProfileAvatar(u.id, u.name, radius: 40)),
        const SizedBox(height: 8),
        Center(
          child: Text(
            u.name,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        Center(
          child: Text(
            u.specialty ?? '',
            style: const TextStyle(color: C.muted),
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const _Badge(Icons.person_outline_rounded, C.purple),
                title: const Text('Informations du compte'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const AccountInformationScreen(),
                  ),
                ),
              ),
              const Divider(height: 1),

              SwitchListTile(
                secondary: const _Badge(Icons.notifications_none_rounded, C.warn),
                title: const Text('Notifications push'),
                value: _push,
                onChanged: (v) => setState(() => _push = v),
              ),
              const Divider(height: 1),

              ListTile(
                leading: const _Badge(Icons.person_add_alt_1_rounded, C.blue),
                title: const Text('Associer un patient'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const LinkPatientScreen(),
                  ),
                ),
              ),
              const Divider(height: 1),

              ListTile(
                leading: const _Badge(Icons.headset_mic_outlined, C.teal),
                title: const Text('Ma secrétaire'),
                subtitle: const Text('Créer un compte assistant médical'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CreateSecretaryScreen(),
                  ),
                ),
              ),
              const Divider(height: 1),

              // Préférences d'affichage
              ListTile(
                leading: const _Badge(Icons.palette_outlined, Color(0xFFEC4899)),
                title: const Text('Préférences d’affichage'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const DisplayPreferencesScreen(),
                  ),
                ),
              ),
              const Divider(height: 1),

              ListTile(
                leading: const _Badge(Icons.lock_outline_rounded, C.ok),
                title: const Text('Sécurité (mot de passe)'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SecurityScreen(),
                  ),
                ),
              ),
              // À propos
              ListTile(
                leading: const _Badge(Icons.info_outline_rounded, C.muted),
                title: const Text('À propos de CardioCare'),
                subtitle: const Text(
                  'Projet pédagogique, non dispositif médical',
                ),
                onTap: () => showDialog(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Avertissement'),
                    content: const DisclaimerNote(),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Compris'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: C.crit,
            side: const BorderSide(color: C.crit),
          ),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Se déconnecter'),
          onPressed: () => context.read<AppState>().signOut(),
        ),
      ],
    );
  }
}

/// Icône colorée dans une pastille arrondie teintée.
class _Badge extends StatelessWidget {
  const _Badge(this.icon, this.color);
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
            color: color.withOpacity(.12),
            borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: color, size: 22),
      );
}
