import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/secretary_store.dart';
import 'create_patient_screen.dart';
import 'secretary_widgets.dart';

/// Envoyer ou renvoyer un code d'accès à un patient pas encore associé.
class SendCodeScreen extends StatelessWidget {
  const SendCodeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    final list =
        store.patients.where((p) => p.state == PatientState.pending).toList();
    return GScaffold(
      title: 'Envoyer un code d’accès',
      body: list.isEmpty
          ? const Center(
              child: Text('Aucun patient en attente.',
                  style: TextStyle(color: C.muted)))
          : ListView(padding: const EdgeInsets.all(16), children: [
              for (final p in list) ...[
                Row(children: [
                  InitialsAvatar(p.name),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(p.name,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w900)),
                        Text(p.contact,
                            style: const TextStyle(color: C.muted)),
                      ])),
                ]),
                const SizedBox(height: 8),
                CodeCard(p),
                const SizedBox(height: 10),
              ]
            ]),
    );
  }
}
