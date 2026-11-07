import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../alert_tile.dart';
import 'alert_detail_screen.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  Severity? _sev;
  AlertStatus? _status;

  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    return Column(children: [
      const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Align(alignment: Alignment.centerLeft,
          child: Text('Alertes', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)))),
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Row(children: [
        Expanded(child: DropdownButtonFormField<Severity?>(
          value: _sev, decoration: const InputDecoration(labelText: 'Gravité'),
          items: const [
            DropdownMenuItem(value: null, child: Text('Toutes')),
            DropdownMenuItem(value: Severity.attention, child: Text('Attention')),
            DropdownMenuItem(value: Severity.critical, child: Text('Critique')),
          ],
          onChanged: (v) => setState(() => _sev = v))),
        const SizedBox(width: 10),
        Expanded(child: DropdownButtonFormField<AlertStatus?>(
          value: _status, decoration: const InputDecoration(labelText: 'Statut'),
          items: [const DropdownMenuItem(value: null, child: Text('Tous')),
            for (final s in AlertStatus.values) DropdownMenuItem(value: s, child: Text(alertStatusLabel(s)))],
          onChanged: (v) => setState(() => _status = v))),
      ])),
      Expanded(child: AsyncView<List<AlertItem>>(
        key: ValueKey('$_sev$_status'),
        refreshOn: api.changes, // mise à jour en temps réel
        load: () async {
          final l = await api.alerts(severity: _sev, status: _status);
          // critiques non traitées en premier, puis par date
          l.sort((a, b) {
            int rank(AlertItem x) => x.status == AlertStatus.handled ? 2 : (x.severity == Severity.critical ? 0 : 1);
            final r = rank(a).compareTo(rank(b));
            return r != 0 ? r : b.at.compareTo(a.at);
          });
          return l;
        },
        builder: (c, l) => l.isEmpty
            ? const Center(child: Text('Aucune alerte.', style: TextStyle(color: C.muted)))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                for (final a in l) AlertTile(a, showName: true, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlertDetailScreen(alertId: a.id)))),
              ]),
      )),
    ]);
  }
}
