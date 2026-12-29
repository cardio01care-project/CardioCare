import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import 'patient_detail_screen.dart';

class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});
  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  String _q = '';
  Severity? _f;

  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    return AsyncView<List<Patient>>(
      refreshOn: api.changes,
      load: api.patients,
      builder: (c, all) {
        int n(Severity? s) => s == null ? all.length : all.where((p) => p.status == s).length;
        final list = all.where((p) => (_f == null || p.status == _f) && p.name.toLowerCase().contains(_q.toLowerCase())).toList();
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
          const Text('Mes patients', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Rechercher un patient…')),
          const SizedBox(height: 10),
          if (all.any((p) => p.status != null)) SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
            for (final e in <(String, Severity?)>[('Tous', null), ('Normal', Severity.normal), ('Attention', Severity.attention), ('Critique', Severity.critical)])
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text('${e.$1} (${n(e.$2)})'), selected: _f == e.$2, onSelected: (_) => setState(() => _f = e.$2))),
          ])),
          const SizedBox(height: 10),
          for (final p in list)
            AppCard(
              margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PatientDetailScreen(patientId: p.id))),
              child: Row(children: [
                Avatar(p.name, radius: 22), const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (p.age == null)
                    const Text('Profil à compléter')
                  else ...[
                    Text('${p.age} ans • ${p.sex} • ${p.phone ?? "Non renseigné"}'),
                    Text('Maladies connues : ${p.conditions.join(', ')}',
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                  Text(p.lastBpm == null || p.lastAt == null ? 'Dernière mesure non disponible' : '${p.lastBpm} BPM • ${fmtAgo(p.lastAt!)}', style: const TextStyle(fontSize: 12, color: C.muted)),
                ])),
                if (p.status != null) SevPill(p.status!), const Icon(Icons.chevron_right_rounded, color: C.muted),
              ]),
            ),
          if (list.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('Aucun patient.', style: TextStyle(color: C.muted)))),
        ]);
      },
    );
  }
}
