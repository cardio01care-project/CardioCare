import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../domain/monitor_controller.dart';
import '../../state/app_state.dart';
import 'display_preferences_screen.dart';
import 'notifications_settings_screen.dart';
import '../login/commun/change_password_screen.dart';
import 'thresholds_info_screen.dart';

class PatientProfileScreen extends StatelessWidget {
  const PatientProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user!;
    final link = app.link;
    final loading = app.linkLoading && !app.isOfflineAuthorized;
    final available = app.linkVerified && !app.isOfflineAuthorized;
    final ok = available && link.status == LinkStatus.accepted;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Mon profil',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            ProfileAvatar(u.id, u.name, radius: 34),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    u.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    'Patient${u.age != null ? ' • ${u.age} ans' : ''}',
                    style: const TextStyle(color: C.muted),
                  ),
                  if (u.conditions.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final c in u.conditions) Pill(c, color: C.blue),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Tile(
          icon: ok ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
          color: ok ? C.ok : C.warn,
          title: 'Médecin associé',
          loading: loading,
          subtitle: loading
              ? 'Chargement…'
              : !available
              ? 'Non disponible'
              : ok
                  ? link.doctorName ?? 'Non disponible'
                  : 'Aucun médecin associé',
        ),
        _Tile(
          icon: Icons.notifications_none_rounded,
          color: C.warn,
          title: 'Notifications',
          subtitle: 'Alertes, suivi et rappels',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const NotificationsSettingsScreen(),
            ),
          ),
        ),
        _Tile(
          icon: Icons.tune_rounded,
          color: C.blue,
          title: 'Seuils de détection',
          subtitle:
              'Non disponible',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const ThresholdsInfoScreen(),
            ),
          ),
        ),
        _Tile(
          icon: Icons.palette_outlined,
          color: C.red,
          title: 'Préférences d’affichage',
          subtitle: 'Thème de l’application',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const DisplayPreferencesScreen()),
          ),
        ),
        _Tile(
          icon: Icons.lock_outline_rounded,
          color: C.red,
          title: 'Sécurité (mot de passe)',
          subtitle: 'Modifier votre mot de passe',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const ChangePasswordScreen(),
            ),
          ),
        ),
        _Tile(
          icon: Icons.info_outline_rounded,
          color: C.muted,
          title: 'Avertissement',
          subtitle: 'Projet pédagogique, non dispositif médical',
          onTap: () => showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Avertissement'),
              content: const DisclaimerNote(),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Compris'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: C.crit,
            side: const BorderSide(color: C.crit),
          ),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Se déconnecter'),
          onPressed: () async {
            final monitor = context.read<MonitorController>();
            await monitor.stop();
            if (!context.mounted) return;
            if (monitor.unsavedMeasurementCount > 0) {
              final proceed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Mesures non enregistrées'),
                  content: const Text('Des mesures ne sont pas encore enregistrées. '
                      'La déconnexion peut entraîner leur perte.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Rester et réessayer')),
                    TextButton(onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Se déconnecter')),
                  ],
                ),
              );
              if (proceed != true || !context.mounted) return;
            }
            await context.read<AppState>().signOut();
          },
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.loading = false,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title, subtitle;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
            if (loading)
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(icon, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12, color: C.muted),
                  ),
                ],
              ),
            ),
            if (onTap != null)
              const Icon(Icons.chevron_right_rounded, color: C.muted),
          ],
        ),
      );
}
