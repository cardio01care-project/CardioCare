import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../domain/monitor_controller.dart';
import '../../state/app_state.dart';
import 'link_doctor_screen.dart';
import 'notifications_settings_screen.dart';
import 'thresholds_info_screen.dart';
import 'display_preferences_screen.dart';

class PatientProfileScreen extends StatelessWidget {
  const PatientProfileScreen({super.key});

  Future<void> _showConsentDetails(
    BuildContext context,
    bool consentAccepted,
    String? doctorName,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Consentement'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  consentAccepted
                      ? Icons.check_circle_rounded
                      : Icons.info_outline_rounded,
                  color: consentAccepted ? C.ok : C.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    consentAccepted
                        ? 'Partage des données : Accepté'
                        : 'Partage des données : non actif',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Le partage peut concerner les informations suivantes :',
            ),
            const SizedBox(height: 8),
            const _ConsentInfoRow('Mesures cardiaques (BPM)'),
            const _ConsentInfoRow('Alertes et anomalies détectées'),
            const _ConsentInfoRow('Historique du suivi cardiaque'),
            if (doctorName != null && doctorName.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Médecin associé : $doctorName'),
            ],
            const SizedBox(height: 12),
            const Text(
              'Cette interface est une présentation frontend. La gestion réelle du consentement sera connectée au backend.',
              style: TextStyle(fontSize: 12, color: C.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fermer'),
          ),
          if (consentAccepted)
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                _confirmConsentRevocation(context);
              },
              child: const Text(
                'Révoquer mon consentement',
                style: TextStyle(color: C.crit),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmConsentRevocation(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFF8E6E6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        title: const Text(
          'Révoquer le consentement ?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Voulez-vous vraiment demander la révocation de votre consentement au partage de vos données cardiaques ?',
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: C.crit,
                      side: const BorderSide(color: C.crit),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Annuler'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: C.crit,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'La révocation sera activée après la connexion au backend.',
                          ),
                        ),
                      );
                    },
                    child: const Text('Confirmer'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user!;
    final link = app.link;
    final ok = link.status == LinkStatus.accepted;
    final thresholds = context.watch<MonitorController>().thresholds;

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
            Avatar(u.name, radius: 34),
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
          subtitle: link.status == LinkStatus.none
              ? 'Aucun médecin associé'
              : '${link.doctorName ?? ''}${link.specialty != null ? '\n${link.specialty}' : ''}',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const LinkDoctorScreen()),
          ),
        ),
        _Tile(
          icon: Icons.verified_user_rounded,
          color: ok ? C.ok : C.muted,
          title: 'Consentement',
          subtitle: ok
              ? 'Partage des données : Accepté'
              : 'Partage des données : non actif',
          onTap: () => _showConsentDetails(
            context,
            ok,
            link.doctorName,
          ),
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
              'Définis par votre médecin : ${thresholds.low}–${thresholds.high} BPM',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const ThresholdsInfoScreen(),
            ),
          ),
        ),
        AppCard(
          margin: const EdgeInsets.only(bottom: 10),
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(
              Icons.palette_outlined,
              color: C.red,
            ),
            title: const Text(
              'Préférences d’affichage',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Thème, taille du texte et accessibilité',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const DisplayPreferencesScreen(),
                ),
              );
            },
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
            await context.read<MonitorController>().stop();
            if (context.mounted) await context.read<AppState>().signOut();
          },
        ),
      ],
    );
  }
}

class _ConsentInfoRow extends StatelessWidget {
  const _ConsentInfoRow(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            const Icon(Icons.check_rounded, size: 17, color: C.ok),
            const SizedBox(width: 7),
            Expanded(child: Text(label)),
          ],
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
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
