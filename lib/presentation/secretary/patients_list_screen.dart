import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/secretary_store.dart';
import 'create_patient_screen.dart';
import 'secretary_widgets.dart';

class SecretaryPatientsScreen extends StatefulWidget {
  const SecretaryPatientsScreen({super.key});
  @override
  State<SecretaryPatientsScreen> createState() => _State();
}

class _State extends State<SecretaryPatientsScreen> {
  String _q = '';
  PatientState? _filter;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    final all = store.patients;
    final list = all
        .where((p) =>
            (_filter == null || p.state == _filter) &&
            p.name.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    int count(PatientState s) => all.where((p) => p.state == s).length;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecTitle('Liste des patients', store.officialMode ? store.officialStatus : '${all.length} patients',
          trailing: IconButton.filled(
              style: IconButton.styleFrom(
                  backgroundColor: C.teal,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14))),
              tooltip: 'Créer un compte patient',
              icon: const Icon(Icons.person_add_alt_1_rounded),
              onPressed: () =>
                  pushSec(context, const CreatePatientScreen()))),
      const SizedBox(height: 14),
      TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Rechercher un patient')),
      const SizedBox(height: 10),
      SecSegmented<PatientState?>(
        value: _filter,
        onChanged: (v) => setState(() => _filter = v),
        options: [
          (null, 'Tous', all.length),
          (PatientState.associated, 'Associés',
              count(PatientState.associated)),
          (PatientState.pending, 'En attente', count(PatientState.pending)),
        ],
      ),
      const SizedBox(height: 12),
      if (list.isEmpty)
        const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
                child:
                    Text('Aucun patient.', style: TextStyle(color: C.muted)))),
      for (final p in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SecCard(
              child: Row(children: [
            InitialsAvatar(p.name),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(p.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(p.contact,
                      style: const TextStyle(color: C.muted, fontSize: 12.5)),
                  if (p.requestId != null)
                    Text(p.doctor,
                        style: const TextStyle(color: C.muted, fontSize: 12.5)),
                ])),
            p.state == PatientState.associated
                ? const StatusChip('Associé', C.ok)
                : const StatusChip('En attente', C.warn),
          ])),
        ),
    ]);
  }
}
