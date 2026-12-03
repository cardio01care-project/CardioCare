import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/repositories/local_first_api.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../alert_tile.dart';
import 'alert_detail_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;
  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    final name = context.watch<AppState>().user!.name;
    final first = name.replaceFirst('Dr. ', '').split(' ').first;
    return AsyncView<(DashboardStats, List<AlertItem>)>(
      refreshOn: api.changes,
      load: () async => (await api.dashboard(), await api.alerts()),
      builder: (c, d) {
        final (s, alerts) = d;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Bonjour Dr. $first 👋', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
              const Text('Gestion de vos patients', style: TextStyle(color: C.muted)),
            ])),
            const Brand(size: 34, showTagline: false),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            _Stat(s.patients, 'Patients', Icons.groups_rounded, C.blue, () => onNavigate(1)),
            const SizedBox(width: 10),
            _Stat(s.toTreat, 'Alertes à traiter', Icons.warning_amber_rounded, C.crit, () => onNavigate(2)),
            const SizedBox(width: 10),
            _Stat(s.attention, 'En attention', Icons.report_gmailerrorred_rounded, C.warn, () => onNavigate(1)),
          ]),
          SectionLabel('Alertes récentes', trailing: TextButton(onPressed: () => onNavigate(2), child: const Text('Voir tout'))),
          if (alerts.isEmpty) const Text('Aucune alerte.', style: TextStyle(color: C.muted)),
          for (final a in alerts.take(3))
            AlertTile(a, showName: true, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlertDetailScreen(alertId: a.id)))),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _Quick(Icons.groups_rounded, 'Mes patients', 'Liste et suivi', () => onNavigate(1))),
            const SizedBox(width: 10),
            Expanded(child: _Quick(Icons.bar_chart_rounded, 'Rapports', 'Statistiques', () => onNavigate(3))),
          ]),
          const SizedBox(height: 14),
          if (api is LocalFirstApi && api.patientsCachedAt != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                api.patientsFromCache
                    ? 'Hors ligne : données de ${_when(api.patientsCachedAt!)}'
                    : 'Dernière synchronisation : ${_when(api.patientsCachedAt!)}',
                style: TextStyle(
                    fontSize: 12,
                    color: api.patientsFromCache ? C.warn : C.muted),
              ),
            ),
          const DisclaimerNote(compact: true),
        ]);
      },
    );
  }
}

String _when(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'à l’instant';
  if (diff.inMinutes < 60) return 'il y a ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'il y a ${diff.inHours} h';
  return 'il y a ${diff.inDays} j';
}

class _Stat extends StatelessWidget {
  const _Stat(this.n, this.label, this.icon, this.color, this.onTap);
  final int n;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.black, .2)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
                boxShadow: [BoxShadow(color: color.withOpacity(.3), blurRadius: 14, offset: const Offset(0, 6))]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(height: 6),
              TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: n.toDouble()), duration: const Duration(milliseconds: 700),
                  builder: (_, v, __) => Text('${v.round()}', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900, height: 1))),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

class _Quick extends StatelessWidget {
  const _Quick(this.icon, this.title, this.sub, this.onTap);
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => AppCard(onTap: onTap, child: Column(children: [
        Icon(icon, color: C.purple, size: 30), const SizedBox(height: 4),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        Text(sub, style: const TextStyle(fontSize: 12, color: C.muted)),
      ]));
}
