import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/secretary_store.dart';
import 'secretary_widgets.dart';

/// Suivi administratif des alertes : la secrétaire ne voit pas de données
/// médicales, seulement qui, quoi, quand, et l'état du suivi.
class AdminAlertsScreen extends StatefulWidget {
  const AdminAlertsScreen({super.key});
  @override
  State<AdminAlertsScreen> createState() => _AdminAlertsState();
}

class _AdminAlertsState extends State<AdminAlertsScreen> {
  FollowUp _tab = FollowUp.toFollow;

  static const _labels = {
    FollowUp.toFollow: 'À suivre',
    FollowUp.sent: 'Envoyée',
    FollowUp.seen: 'Vue',
    FollowUp.handled: 'Traitée',
  };

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    final list = store.alerts.where((a) => a.followUp == _tab).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecTitle('Suivi des alertes',
          '${store.alertsToFollow} à suivre'),
      const SizedBox(height: 12),
      SecSegmented<FollowUp>(
        value: _tab,
        onChanged: (v) => setState(() => _tab = v),
        options: [
          for (final f in FollowUp.values)
            (f, _labels[f]!,
                store.alerts.where((a) => a.followUp == f).length),
        ],
      ),
      const SizedBox(height: 10),
      if (list.isEmpty)
        const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
                child: Text('Aucune alerte.', style: TextStyle(color: C.muted)))),
      for (final a in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SecCard(
              accent: a.critical ? C.crit : C.warn,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconBadge(
                  a.critical
                      ? Icons.warning_amber_rounded
                      : Icons.notifications_active_rounded,
                  a.critical ? C.crit : C.warn),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(a.patientName,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${a.title} · ${sinceLabel(a.date)}',
                        style:
                            const TextStyle(color: C.muted, fontSize: 12.5)),
                  ])),
              StatusChip(a.critical ? 'Critique' : 'Attention',
                  a.critical ? C.crit : C.warn),
            ]),
            if (a.followUp != FollowUp.handled) ...[
              const SizedBox(height: 12),
              Row(children: [
                if (a.followUp == FollowUp.toFollow)
                  Expanded(
                      child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(44)),
                          icon: const Icon(Icons.send_rounded, size: 18),
                          label: const Text('Informer le médecin'),
                          onPressed: () {
                            store.setFollowUp(a, FollowUp.sent);
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'Médecin informé (démo : aucun message réel).')));
                          })),
                if (a.followUp == FollowUp.sent ||
                    a.followUp == FollowUp.seen)
                  Expanded(
                      child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(44)),
                          onPressed: () =>
                              store.setFollowUp(a, FollowUp.handled),
                          child: const Text('Marquer comme traitée'))),
              ]),
            ],
          ])),
        ),
    ]);
  }
}
