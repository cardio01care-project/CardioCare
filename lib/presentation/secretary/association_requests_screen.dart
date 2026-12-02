import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/secretary_store.dart';
import 'secretary_widgets.dart';

class AssociationRequestsScreen extends StatelessWidget {
  const AssociationRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    final list = store.requests;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecTitle('Demandes d’association',
          '${store.pendingRequests} en attente de validation'),
      const SizedBox(height: 14),
      if (list.isEmpty)
        const Center(
            child: Text('Aucune demande.', style: TextStyle(color: C.muted))),
      for (final r in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SecCard(
              accent: C.warn,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  InitialsAvatar(r.patientName),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(r.patientName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 15)),
                        Text('${r.doctor} · ${sinceLabel(r.date)}',
                            style: const TextStyle(
                                color: C.muted, fontSize: 12.5)),
                      ])),
                  if (r.state == RequestState.pending)
                    const StatusChip('En attente', C.warn),
                  if (r.state == RequestState.accepted)
                    const StatusChip('Acceptée', C.ok),
                  if (r.state == RequestState.refused)
                    const StatusChip('Refusée', C.crit),
                ]),
                if (r.state == RequestState.pending) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                        child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                foregroundColor: C.crit,
                                side: BorderSide(
                                    color: C.crit.withOpacity(.5))),
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => store.answer(r, false),
                            label: const Text('Refuser'))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(46)),
                            icon: const Icon(Icons.check_rounded, size: 20),
                            onPressed: () => store.answer(r, true),
                            label: const Text('Accepter'))),
                  ]),
                ],
              ])),
        ),
    ]);
  }
}
