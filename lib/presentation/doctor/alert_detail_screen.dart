import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';

class AlertDetailScreen extends StatefulWidget {
  const AlertDetailScreen({super.key, required this.alertId});
  final String alertId;
  @override
  State<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends State<AlertDetailScreen> {
  final _note = TextEditingController();
  late final CardioApi _api = context.read<CardioApi>();
  bool _noteInit = false;

  @override
  void initState() {
    super.initState();
    // Ouvrir l'alerte la marque « vue » (accusé de réception).
    _api.alerts().then((l) {
      final a = l.where((x) => x.id == widget.alertId).firstOrNull;
      if (a != null && a.status == AlertStatus.sent) _api.updateAlert(a.id, status: AlertStatus.seen);
    });
  }

  Future<void> _set(AlertStatus s) async {
    await _api.updateAlert(widget.alertId, status: s, note: _note.text.trim().isEmpty ? null : _note.text.trim());
  }

  @override
  Widget build(BuildContext context) => GScaffold(
        title: "Détail de l'alerte",
        body: AsyncView<AlertItem>(
          refreshOn: _api.changes,
          load: () async => (await _api.alerts()).firstWhere((x) => x.id == widget.alertId),
          builder: (c, a) {
            if (!_noteInit) { _note.text = a.note ?? ''; _noteInit = true; }
            final step = switch (a.status) { AlertStatus.sent => 0, AlertStatus.seen => 1, AlertStatus.inProgress => 1, AlertStatus.handled => 2 };
            return ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                Avatar(a.patientName, radius: 24), const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.patientName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  Text('ID : ${a.patientId}', style: const TextStyle(color: C.muted, fontSize: 12.5)),
                ])),
                SevPill(a.severity, filled: true),
              ]),
              const SizedBox(height: 14),
              AppCard(child: Column(children: [
                _row(Icons.favorite_border_rounded, 'Type', alertTypeLabel(a.type)), const Divider(),
                _row(Icons.favorite_rounded, 'BPM', a.bpm == null ? '--' : '${a.bpm} BPM'), const Divider(),
                _row(Icons.timer_outlined, 'Durée', a.durationS > 0 ? fmtDuration(a.durationS) : 'Immédiate'), const Divider(),
                _row(Icons.event_outlined, 'Date', fmtAgo(a.at)),
                if (a.simulated) ...[const Divider(), _row(Icons.science_outlined, 'Source', 'Simulation')],
                if (a.position != null) ...[const Divider(), _row(Icons.place_outlined, 'Position (GPS)', a.position!)],
              ])),
              const SectionLabel('Progression du traitement'),
              AppCard(child: Row(children: [
                _Step('Envoyée', step >= 0, step > 0), _Line(step > 0),
                _Step('Vue', step >= 1, step > 1), _Line(step > 1),
                _Step('Traitée', step >= 2, false),
              ])),
              const SectionLabel('Ajouter une note (facultatif)'),
              TextField(controller: _note, maxLines: 3, decoration: const InputDecoration(hintText: 'Ex. : patient contacté, état stabilisé…')),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: a.status == AlertStatus.sent ? () => _set(AlertStatus.seen) : null, child: const Text('Marquer comme vue'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton.icon(
                    icon: const Icon(Icons.check_rounded, size: 18),
                    onPressed: a.status == AlertStatus.handled ? null : () => _set(AlertStatus.handled),
                    label: const Text('Marquer traitée', style: TextStyle(fontSize: 14)))),
              ]),
              if (a.status == AlertStatus.seen)
                TextButton(onPressed: () => _set(AlertStatus.inProgress), child: const Text('Passer en « En cours »')),
            ]);
          },
        ),
      );

  Widget _row(IconData i, String k, String v) => Row(children: [
        Icon(i, size: 20, color: C.muted), const SizedBox(width: 10),
        Text(k, style: const TextStyle(color: C.muted)), const Spacer(), Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
      ]);
}

class _Step extends StatelessWidget {
  const _Step(this.label, this.done, this.passed);
  final String label;
  final bool done, passed;
  @override
  Widget build(BuildContext context) => Column(children: [
        Icon(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: done ? C.ok : C.line, size: 28),
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: done ? C.ink : C.muted)),
      ]);
}

class _Line extends StatelessWidget {
  const _Line(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) => Expanded(child: Container(height: 3, margin: const EdgeInsets.only(bottom: 16), color: on ? C.ok : C.line));
}
