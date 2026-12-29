import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import '../../state/app_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/local/authorized_reads.dart' show transportFailure;
import '../../domain/doctor_alerts_controller.dart';
import '../../data/models.dart';
import '../../data/repositories/local_first_api.dart';
import 'doctor_alerts_view.dart';

class AlertDetailScreen extends StatefulWidget {
  const AlertDetailScreen({super.key, required this.alertId});
  final String alertId;
  @override
  State<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends State<AlertDetailScreen> {
  final _note = TextEditingController();
  late final CardioApi _api = context.read<CardioApi>();
  bool _saving = false;
  AlertItem? _noteBase;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _edit(AlertItem alert, {AlertStatus? status, bool setNote = false}) async {
    final api = _api;
    final offline = context.read<AppState>().isOfflineAuthorized;
    if (_saving || api is! LocalFirstApi || (offline && !setNote)) return;
    final feed = context.read<DoctorAlertsController>();
    final text = _note.text.trim();
    final note = setNote && text.isNotEmpty ? text : null;
    setState(() => _saving = true);
    try {
      if (offline) {
        await feed.queueNote(alert, note);
      } else {
        try {
          await api.editDoctorAlert(alert, status: status, setNote: setNote, note: note);
          if (setNote) await feed.discardNote(alert.id);
        } catch (e) {
          if (!setNote || !transportFailure(e)) rethrow;
          await feed.queueNote(alert, note);
        }
      }
      if (mounted && setNote) {
        _note.text = note ?? '';
        _noteBase = null;
      }
    } catch (error) {
      if (!mounted) return;
      final message = error is PostgrestException && error.code == '40001'
          ? 'Cette alerte a changé. Rouvrez-la avant de réessayer.'
          : 'Modification non confirmée. Vérifiez votre connexion ou vos droits.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return GScaffold(
        title: "Détail de l'alerte",
        body: DoctorAlertsView(
          builder: (c, data) {
              final a = data.alerts.where((x) => x.id == widget.alertId).firstOrNull;
              if (a == null) return const Center(child: Text('Alerte indisponible.'));
              final base = _noteBase;
              if (base == null || _note.text == (base.note ?? '')) {
                if (_note.text != (a.note ?? '')) _note.text = a.note ?? '';
                _noteBase = a;
              } else if (a.note == base.note) {
                // A status-only refresh does not invalidate a draft note.
                _noteBase = a;
              }
            final canEdit = !_saving && state.user?.role == Role.doctor &&
                (a.syncRevision ?? 0) > 0 && _api is LocalFirstApi;
            final canChangeStatus = canEdit && !state.isOfflineAuthorized;
            final feed = context.watch<DoctorAlertsController>();
            final pending = feed.pendingNotes[a.id];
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
                const Divider(), _row(Icons.science_outlined, 'Source', a.source.label),
                if (a.position != null) ...[const Divider(), _row(Icons.place_outlined, 'Position (GPS)', a.position!)],
              ])),
              const SectionLabel('Progression du traitement'),
              AppCard(child: Row(children: [
                _Step('Envoyée', step >= 0, step > 0), _Line(step > 0),
                _Step('Vue', step >= 1, step > 1), _Line(step > 1),
                _Step('Traitée', step >= 2, false),
              ])),
                const SectionLabel('Note'),
                TextField(
                  controller: _note,
                  enabled: canEdit,
                  maxLines: 3,
                ),
                TextButton(
                  onPressed: canEdit
                      ? () => _edit(_noteBase ?? a, setNote: true) : null,
                  child: const Text('Enregistrer la note'),
                ),
                if (state.isOfflineAuthorized)
                  const Text('Hors ligne : la note sera envoyée au retour de la connexion. Statut modifiable en ligne uniquement.'),
                if (pending != null) AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pending['conflict'] == true
                      ? 'Non envoyée : la note a changé sur le serveur.'
                      : 'En attente d’envoi (pas encore reçue)',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text((pending['note'] as String?) ?? '(effacer la note)'),
                  if (pending['conflict'] == true) ...[
                    Text('Note du serveur : ${a.note ?? '(vide)'}'),
                    TextButton(onPressed: () => feed.overwriteNote(a), child: const Text('Envoyer la mienne')),
                  ],
                  TextButton(onPressed: () => feed.discardNote(a.id), child: const Text('Supprimer')),
                ])),
                Row(children: [
                  Expanded(child: OutlinedButton(
                    onPressed: canChangeStatus && a.status == AlertStatus.sent
                        ? () => _edit(a, status: AlertStatus.seen) : null,
                    child: const Text('Marquer comme vue'),
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton.icon(
                    icon: const Icon(Icons.check_rounded, size: 18),
                    onPressed: canChangeStatus && a.status != AlertStatus.handled
                        ? () => _edit(a, status: AlertStatus.handled) : null,
                    label: const Text('Marquer traitée', style: TextStyle(fontSize: 14)),
                  )),
                ]),
                if (a.status == AlertStatus.seen)
                  TextButton(
                    onPressed: canChangeStatus
                        ? () => _edit(a, status: AlertStatus.inProgress) : null,
                    child: const Text('Passer en « En cours »'),
                  ),
            ]);
          },
        ),
      );
  }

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
