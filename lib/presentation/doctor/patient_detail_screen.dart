import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../alert_tile.dart';
import 'alert_detail_screen.dart';
import 'doctor_alerts_view.dart';
import 'report_screen.dart';
import 'thresholds_screen.dart';

class PatientDetailScreen extends StatefulWidget {
  const PatientDetailScreen({super.key, required this.patientId});
  final String patientId;
  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  int _tab = 0, _range = 1; // plages : 1h, 6h, 24h, 7j
  static const _hours = [1, 6, 24, 168];
  static const _labels = ['1 h', '6 h', '24 h', '7 j'];

  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    return GScaffold(
      title: 'Détail du patient',
      body: AsyncView<Patient>(
        refreshOn: api.changes,
        load: () => api.patient(widget.patientId),
        builder: (c, p) => Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Row(children: [
            Avatar(p.name, radius: 26), const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              Text(p.age == null ? 'Profil à compléter' : '${p.age} ans • ${p.sex}', style: const TextStyle(color: C.muted, fontSize: 12.5)),
            ])),
            const Pill('Suivi actif', color: C.ok, icon: Icons.check_circle_rounded),
          ])),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 0, label: Text('Suivi')), ButtonSegment(value: 1, label: Text('Alertes')), ButtonSegment(value: 2, label: Text('Infos'))],
            selected: {_tab}, onSelectionChanged: (s) => setState(() => _tab = s.first))),
          Expanded(child: switch (_tab) { 0 => _follow(api, p), 1 => _alerts(p), _ => _infos(p) }),
        ]),
      ),
    );
  }

  Widget _follow(CardioApi api, Patient p) {
    final to = DateTime.now();
    final from = to.subtract(Duration(hours: _hours[_range]));
    return AsyncView<List<Reading>>(
      key: ValueKey('f$_range'),
      refreshOn: api.changes,
      load: () => api.readings(p.id, from, to),
      builder: (c, r) {
        final bpms = r.where((e)=>p.configuredThresholds != null || e.source == Provenance.real).map((e) => e.bpm).toList();
        final cur = p.lastBpm ?? (bpms.isEmpty ? null : bpms.last);
        final sev = cur == null || p.configuredThresholds == null ? null : severityOfBpm(cur, p.thresholds);
        final avg = bpms.isEmpty ? '--' : (bpms.reduce((a, b) => a + b) / bpms.length).round().toString();
        return ListView(padding: const EdgeInsets.all(16), children: [
            if (r is PartialHistory) Text('Historique partiel • ${fmtLong(r.from)} ${fmtTime(r.from)} – ${fmtLong(r.to)} ${fmtTime(r.to)}'),
          AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Icon(Icons.favorite_rounded, color: C.red, size: 30), const SizedBox(width: 6),
              Text('${cur ?? '--'}', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, height: 1)),
              const Padding(padding: EdgeInsets.only(left: 4, bottom: 4), child: Text('BPM', style: TextStyle(color: C.muted, fontWeight: FontWeight.w700))),
              const Spacer(), if (sev != null) SevPill(sev),
            ]),
            if (p.configuredThresholds == null) const Text('Statistiques des mesures réelles uniquement')
            else Text('Mesure actuelle – ${p.lastAt == null ? '' : fmtAgo(p.lastAt!)}', style: const TextStyle(fontSize: 12, color: C.muted)),
            const SizedBox(height: 10),
            for (final source in Provenance.values)
              if (r.any((x) => x.source == source)) ...[
                Text(source.label),
                BpmChart(spots: toSpots(r.where((x) => x.source == source).toList()),
                    low: p.configuredThresholds?.low, high: p.configuredThresholds?.high),
              ],
          ])),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: StatTile(label: 'Min', value: bpms.isEmpty ? '--' : '${bpms.reduce((a, b) => a < b ? a : b)} BPM', color: C.blue, icon: Icons.south_rounded)),
            const SizedBox(width: 8),
            Expanded(child: StatTile(label: 'Max', value: bpms.isEmpty ? '--' : '${bpms.reduce((a, b) => a > b ? a : b)} BPM', color: C.red, icon: Icons.north_rounded)),
            const SizedBox(width: 8),
            Expanded(child: StatTile(label: 'Moyenne', value: '$avg BPM', color: C.ok, icon: Icons.show_chart_rounded)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            for (var i = 0; i < _labels.length; i++)
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(
                  showCheckmark: false, label: SizedBox(width: double.infinity, child: Text(_labels[i], textAlign: TextAlign.center)),
                  selected: _range == i, onSelected: (_) => setState(() => _range = i)))),
          ]),
        ]);
      },
    );
  }

  Widget _alerts(Patient p) => DoctorAlertsView(
        builder: (c, data) {
          final l = data.alerts.where((a) => a.patientId == p.id);
          return l.isEmpty
            ? const Center(child: Text('Aucune alerte.', style: TextStyle(color: C.muted)))
            : ListView(padding: const EdgeInsets.all(16), children: [
                for (final a in l) AlertTile(a, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlertDetailScreen(alertId: a.id)))),
              ]);
        },
      );

  Widget _infos(Patient p) => ListView(padding: const EdgeInsets.all(16), children: [
        AppCard(child: Column(children: [
          _kv('Âge', p.age == null ? 'Non renseigné' : '${p.age} ans'), const Divider(), _kv('Sexe', p.sex), const Divider(),
          _kv('Téléphone', p.phone ?? 'Non renseigné'), const Divider(),
          _kv('Maladies connues', p.conditions.isEmpty ? 'Non renseignées' : p.conditions.join(', ')),
        ])),
        const SizedBox(height: 12),
        if (p.configuredThresholds == null) const Text('Seuils • Non disponible') else ...[
        AppCard(child: Column(children: [
          _kv('Seuil bas', '${p.thresholds.low} BPM'), const Divider(),
          _kv('Seuil haut', '${p.thresholds.high} BPM'), const Divider(),
          _kv('Durée minimale', '${p.thresholds.minDurationS} s'),
        ])),
        const SizedBox(height: 14),
        FilledButton.icon(icon: const Icon(Icons.tune_rounded), label: const Text('Modifier les seuils'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThresholdsScreen(patient: p)))),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(icon: const Icon(Icons.description_outlined), label: const Text('Rapport du patient'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReportScreen(patient: p)))),
      ]);

  Widget _kv(String k, String v) => Row(children: [
        Text(k, style: const TextStyle(color: C.muted)), const SizedBox(width: 16),
        Expanded(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]);
}
