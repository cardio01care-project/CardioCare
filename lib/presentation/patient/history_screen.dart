import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/repositories/local_first_api.dart';
import '../../state/app_state.dart';
import '../alert_tile.dart';

class PatientHistoryScreen extends StatefulWidget {
  const PatientHistoryScreen({super.key});
  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

class _PatientHistoryScreenState extends State<PatientHistoryScreen> {
  int _tab = 0, _range = 0; // 0 jour, 1 semaine, 2 mois
  DateTime _anchor = DateTime.now();
  Severity? _sev;

  static const _days = [1, 7, 30];

  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    final uid = context.read<AppState>().user!.id;
    final isToday = DateUtils.isSameDay(_anchor, DateTime.now());
    final end = DateTime(_anchor.year, _anchor.month, _anchor.day).add(const Duration(days: 1));
    final from = end.subtract(Duration(days: _days[_range]));
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: Row(children: [
        const Expanded(child: Text('Historique', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
      ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SegmentedButton<int>(
        showSelectedIcon: false,
        segments: const [ButtonSegment(value: 0, icon: Icon(Icons.show_chart_rounded), label: Text('Mesures')), ButtonSegment(value: 1, icon: Icon(Icons.notifications_none_rounded), label: Text('Alertes'))],
        selected: {_tab}, onSelectionChanged: (s) => setState(() => _tab = s.first))),
      const SizedBox(height: 8),
      if (_tab == 0) ...[
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 0, label: Text('Jour')), ButtonSegment(value: 1, label: Text('Semaine')), ButtonSegment(value: 2, label: Text('Mois'))],
          selected: {_range}, onSelectionChanged: (s) => setState(() => _range = s.first))),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(icon: const Icon(Icons.chevron_left_rounded), onPressed: () => setState(() => _anchor = _anchor.subtract(Duration(days: _days[_range])))),
          Text(isToday ? "Aujourd'hui, ${fmtLong(_anchor)}" : fmtLong(_anchor), style: const TextStyle(fontWeight: FontWeight.w700)),
          IconButton(icon: const Icon(Icons.chevron_right_rounded), onPressed: isToday ? null : () => setState(() => _anchor = _anchor.add(Duration(days: _days[_range])))),
        ]),
      ] else
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Row(children: [
          for (final e in <(String, Severity?)>[('Toutes', null), ('Attention', Severity.attention), ('Critique', Severity.critical)])
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(e.$1), selected: _sev == e.$2, onSelected: (_) => setState(() => _sev = e.$2))),
        ])),
      Expanded(
        child: _tab == 0
            ? AsyncView<List<Reading>>(
                key: ValueKey('m$_range${_anchor.day}${_anchor.month}'),
                refreshOn: api is LocalFirstApi ? api.measurementChanges : null,
                load: () => api.readings(uid, from, end),
                builder: (c, r) {
                  final latest = r.reversed.take(12).toList();
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                    for (final source in Provenance.values)
                      if (r.any((x)=>x.source==source)) ...[
                        Text(source.label),
                        AppCard(child: BpmChart(spots: toSpots(r.where((x)=>x.source==source).toList()),
                           height: 190)),
                      ],
                    SectionLabel('Mesures (${r.length})'),
                    if (r.isEmpty) const Text('Aucune mesure sur cette période.', style: TextStyle(color: C.muted)),
                    for (final x in latest)
                      AppCard(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Row(children: [
                        Icon(Icons.favorite_rounded, color: C.muted, size: 20), const SizedBox(width: 10),
                        Text('${x.bpm} BPM', style: const TextStyle(fontWeight: FontWeight.w800)), const Spacer(),
                        Text(fmtTime(x.at), style: const TextStyle(color: C.muted)), const SizedBox(width: 10),
                        Flexible(child: Text(x.source.label)),
                      ])),
                  ]);
                })
            : AsyncView<List<AlertItem>>(
                key: ValueKey('a$_sev'),
                refreshOn: api.changes,
                load: () => api.alerts(patientId: uid, severity: _sev),
                builder: (c, l) => l.isEmpty
                    ? const Center(child: Text('Aucune alerte.', style: TextStyle(color: C.muted)))
                    : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [for (final a in l) AlertTile(a)])),
      ),
    ]);
  }
}
