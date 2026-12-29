import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import 'report_pdf.dart';

/// Onglet « Rapports » : choix d'un patient.
class ReportsTab extends StatelessWidget {
  const ReportsTab({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    return AsyncView<List<Patient>>(
      refreshOn: api.changes,
      load: api.patients,
      builder: (c, l) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        const Text('Rapports', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        const Text('Choisissez un patient pour générer son rapport.', style: TextStyle(color: C.muted)),
        const SizedBox(height: 12),
        for (final p in l)
          AppCard(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReportScreen(patient: p))),
              child: Row(children: [
                Avatar(p.name), const SizedBox(width: 12),
                Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800))),
                const Icon(Icons.description_outlined, color: C.muted),
              ])),
      ]),
    );
  }
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.patient});
  final Patient patient;
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  bool _exporting = false;

  Future<void> _export(List<Reading> readings, List<AlertItem> alerts) async {
    if (_exporting) return;
    final state = context.read<AppState>();
    final doctor = state.user;
    final generation = state.authorizedGeneration;
    setState(() => _exporting = true);
    try {
      if (doctor == null || doctor.role != Role.doctor) {
        throw StateError('Session expirée');
      }
      final bytes = await reportPdf(doctor.name, widget.patient,
          (start: _range.start, end: _range.end), readings, alerts);
      if (!mounted || state.user?.id != doctor.id ||
          state.authorizedGeneration != generation) {
        return;
      }
      final filename = 'rapport-${shortPatientId(widget.patient)}.pdf';
      var sharing = false;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (preview) => Scaffold(
          appBar: AppBar(title: const Text('Aperçu du rapport'), actions: [
            StatefulBuilder(builder: (button, update) => IconButton(
              tooltip: 'Partager le PDF',
              icon: sharing
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.share_outlined),
              onPressed: sharing ? null : () async {
                if (sharing) return;
                update(() => sharing = true);
                try {
                  if (state.user?.id != doctor.id || state.authorizedGeneration != generation) {
                    throw StateError('Session expirée');
                  }
                  final box = button.findRenderObject()! as RenderBox;
                  final sent = await Printing.sharePdf(bytes: bytes, filename: filename,
                      bounds: box.localToGlobal(Offset.zero) & box.size);
                  if (!sent) throw StateError('Partage indisponible');
                } catch (_) {
                  if (preview.mounted) {
                    ScaffoldMessenger.of(preview).showSnackBar(
                      const SnackBar(content: Text('Impossible de partager le PDF.')),
                    );
                  }
                } finally {
                  if (button.mounted) update(() => sharing = false);
                }
              },
            )),
          ]),
          body: PdfPreview(
            build: (_) async => bytes,
            useActions: false,
            allowSharing: false,
            canChangeOrientation: false,
            canChangePageFormat: false,
            canDebug: false,
            allowPrinting: false,
            onError: (_, error) => const Center(child: Text('Impossible d’afficher le PDF.')),
          ),
        ),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de générer le PDF. Veuillez réessayer.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  late DateTimeRange _range = DateTimeRange(start: DateTime.now().subtract(const Duration(days: 30)), end: DateTime.now());

  Future<void> _pick() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDateRange: _range);
    if (r != null) setState(() => _range = r);
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    final p = widget.patient;
    return GScaffold(
      title: 'Rapport du patient',
      body: AsyncView<(List<Reading>, List<AlertItem>)>(
        key: ValueKey(_range),
        refreshOn: api.changes,
        load: () async => (await api.readings(p.id, _range.start, _range.end.add(const Duration(days: 1))), await api.alerts(patientId: p.id)),
        builder: (c, d) {
          final (r, a0) = d;
          final a = a0.where((x) => !x.at.isBefore(_range.start) && x.at.isBefore(_range.end.add(const Duration(days: 1)))).toList();
          final b = r.where((e)=>p.configuredThresholds != null || e.source == Provenance.real).map((e) => e.bpm).toList();
          final crit = a.where((x) => x.severity == Severity.critical).length;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Avatar(p.name, radius: 24), const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                Text('${p.age == null ? "Âge non disponible" : "${p.age} ans"} • ID : ${shortPatientId(p)}', style: const TextStyle(color: C.muted, fontSize: 12.5)),
              ])),
            ]),
            const SectionLabel('Période du rapport'),
            AppCard(onTap: _pick, child: Row(children: [
              const Icon(Icons.event_outlined, color: C.muted), const SizedBox(width: 10),
              Expanded(child: Text('Du ${fmtLong(_range.start)} au ${fmtLong(_range.end)}', style: const TextStyle(fontWeight: FontWeight.w700))),
              const Icon(Icons.expand_more_rounded),
            ])),
            if (r is PartialHistory) Text('Historique partiel • ${fmtLong(r.from)} ${fmtTime(r.from)} – ${fmtLong(r.to)} ${fmtTime(r.to)}'),
            const SectionLabel('Aperçu du rapport'),
            AppCard(child: Column(children: [
              _row(Icons.show_chart_rounded, C.blue, 'Mesures', '${r.length} mesures • ${r.where((x)=>x.source==Provenance.simulated).length} simulées • ${r.where((x)=>x.source==Provenance.unknown).length} inconnues'), const Divider(),
              _row(Icons.notifications_none_rounded, C.warn, 'Alertes', '${a.length} alertes ($crit critiques, ${a.where((x)=>x.severity==Severity.attention).length} attention)'), const Divider(),
              _row(Icons.bar_chart_rounded, C.purple, p.configuredThresholds == null ? 'Mesures réelles' : 'Statistiques',
                  b.isEmpty ? '--' : 'Moy. ${(b.reduce((x, y) => x + y) / b.length).round()} • Min ${b.reduce((x, y) => x < y ? x : y)} • Max ${b.reduce((x, y) => x > y ? x : y)} BPM'),
            ])),
            const SizedBox(height: 18),
            FilledButton.icon(
              icon: _exporting
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.picture_as_pdf_outlined),
              label: Text(_exporting ? 'Génération en cours…' : 'Exporter en PDF'),
              onPressed: _exporting ? null : () => _export(r, a)),
          ]);
        },
      ),
    );
  }

  Widget _row(IconData i, Color c, String k, String v) => Row(children: [
        Icon(i, color: c, size: 20), const SizedBox(width: 10),
        Text(k, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(width: 12),
        Expanded(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
      ]);
}
