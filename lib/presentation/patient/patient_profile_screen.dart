import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../domain/monitor_controller.dart';
import '../../state/app_state.dart';
import 'link_doctor_screen.dart';

class PatientProfileScreen extends StatelessWidget {
  const PatientProfileScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user!;
    final link = app.link;
    final ok = link.status == LinkStatus.accepted;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Mon profil', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
      const SizedBox(height: 14),
      Row(children: [
        Avatar(u.name, radius: 34),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(u.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('Patient${u.age != null ? ' • ${u.age} ans' : ''}', style: const TextStyle(color: C.muted)),
          if (u.conditions.isNotEmpty) Wrap(spacing: 6, children: [for (final c in u.conditions) Pill(c, color: C.blue)]),
        ])),
      ]),
      const SizedBox(height: 16),
      _Tile(icon: ok ? Icons.check_circle_rounded : Icons.hourglass_top_rounded, color: ok ? C.ok : C.warn,
          title: 'Médecin associé', subtitle: link.status == LinkStatus.none ? 'Aucun médecin associé' : '${link.doctorName ?? ''}${link.specialty != null ? '\n${link.specialty}' : ''}',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LinkDoctorScreen()))),
      _Tile(icon: Icons.verified_user_rounded, color: ok ? C.ok : C.muted, title: 'Consentement',
          subtitle: ok ? 'Partage des données : Accepté' : 'Partage des données : non actif'),
      _Tile(icon: Icons.notifications_none_rounded, color: C.warn, title: 'Notifications', subtitle: 'Alertes, suivi et rappels'),
      _Tile(icon: Icons.tune_rounded, color: C.blue, title: 'Seuils de détection',
          subtitle: 'Définis par votre médecin : ${context.watch<MonitorController>().thresholds.low}–${context.watch<MonitorController>().thresholds.high} BPM'),
      _Tile(icon: Icons.info_outline_rounded, color: C.muted, title: 'Avertissement', subtitle: 'Projet pédagogique, non dispositif médical',
          onTap: () => showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Avertissement'), content: const DisclaimerNote(), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Compris'))]))),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: C.crit, side: const BorderSide(color: C.crit)),
        icon: const Icon(Icons.logout_rounded), label: const Text('Se déconnecter'),
        onPressed: () async {
          await context.read<MonitorController>().stop();
          if (context.mounted) await context.read<AppState>().signOut();
        }),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.color, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final Color color;
  final String title, subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => AppCard(
        margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14), onTap: onTap,
        child: Row(children: [
          Icon(icon, color: color), const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(subtitle, style: const TextStyle(fontSize: 12, color: C.muted)),
          ])),
          if (onTap != null) const Icon(Icons.chevron_right_rounded, color: C.muted),
        ]),
      );
}
