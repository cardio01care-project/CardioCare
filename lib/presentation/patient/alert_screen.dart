import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/repositories/local_first_api.dart';
import '../../domain/monitor_controller.dart';
import 'symptoms_screen.dart';

class AlertScreen extends StatelessWidget {
  const AlertScreen({super.key, required this.event});
  final AlertEvent event;
  @override
  Widget build(BuildContext context) {
    final d = event.draft;
    // Alerte enregistrée sur le téléphone mais pas encore envoyée au serveur.
    final api = context.read<CardioApi>();
    final localOnly = event.sent && api is LocalFirstApi;
    final tone = localOnly ? C.warn : (event.sent ? C.ok : C.crit);
    final detail = d.label;
    return GScaffold(
      title: 'Alerte cardiaque',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: C.crit.withOpacity(.1), borderRadius: BorderRadius.circular(22), border: Border.all(color: C.crit.withOpacity(.3))),
          child: Column(children: [
            const Icon(Icons.warning_amber_rounded, color: C.crit, size: 46),
            Text(d.type == 'sos' ? 'SOS manuel' : '${d.label} détectée', style: const TextStyle(color: C.crit, fontSize: 22, fontWeight: FontWeight.w900)),
            if (d.bpm != null) Text('BPM : ${d.bpm}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: C.crit)),
          ]),
        ),
        const SizedBox(height: 14),
        AppCard(child: Column(children: [
          _row(Icons.favorite_border_rounded, 'Type', detail),
          const Divider(),
          _row(Icons.timer_outlined, 'Durée', d.durationS > 0 ? fmtDuration(d.durationS) : 'Immédiate'),
          const Divider(),
          Row(children: [
            const Icon(Icons.signal_cellular_alt_rounded, size: 20, color: C.muted), const SizedBox(width: 10),
            const Text('Gravité', style: TextStyle(color: C.muted)), const Spacer(), SevPill(d.severity),
          ]),
        ])),
        const SizedBox(height: 14),
        AppCard(
          color: tone.withOpacity(.08),
          border: tone.withOpacity(.3),
          child: Row(children: [
            Icon(localOnly ? Icons.cloud_off_rounded : (event.sent ? Icons.check_circle_rounded : Icons.error_rounded), color: tone, size: 30),
            const SizedBox(width: 12),
            Expanded(child: localOnly
                ? const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Alerte enregistrée sur le téléphone', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text("Consultez la synchronisation dans l’historique. Réception médicale non confirmée. En cas de symptôme grave, appelez les secours.", style: TextStyle(fontSize: 12.5)),
                  ])
                : event.sent
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Alerte créée', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text('Réception médicale non confirmée.', style: const TextStyle(fontSize: 12.5)),
                  ])
                : const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Alerte non transmise', style: TextStyle(fontWeight: FontWeight.w800, color: C.crit)),
                    Text("Enregistrement non confirmé. En cas de symptôme grave, appelez les secours.", style: TextStyle(fontSize: 12.5)),
                  ])),
          ]),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
            icon: const Icon(Icons.healing_rounded),
            label: const Text('Ajouter des symptômes'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SymptomsScreen(standalone: true, alertId: event.id)))),
        const SizedBox(height: 10),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        const SizedBox(height: 14),
        const DisclaimerNote(),
      ]),
    );
  }

  Widget _row(IconData i, String k, String v) => Row(children: [
        Icon(i, size: 20, color: C.muted), const SizedBox(width: 10),
        Text(k, style: const TextStyle(color: C.muted)), const Spacer(), Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
      ]);
}
