import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';

/// Journal des symptômes. [standalone] = ouvert depuis une alerte (avec bouton retour).
class SymptomsScreen extends StatefulWidget {
  const SymptomsScreen({super.key, this.standalone = false, this.alertId});
  final bool standalone;
  final String? alertId;
  @override
  State<SymptomsScreen> createState() => _SymptomsScreenState();
}

class _SymptomsScreenState extends State<SymptomsScreen> {
  static const _all = ['Palpitations', 'Essoufflement', 'Douleur thoracique', 'Vertiges', 'Fatigue inhabituelle', 'Autre'];
  final _sel = <String>{};
  final _comment = TextEditingController();
  Key _listKey = UniqueKey();

  Future<void> _save() async {
    if (_sel.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sélectionnez au moins un symptôme.')));
      return;
    }
    await context.read<CardioApi>().addSymptoms(
        _sel.toList(), _comment.text.trim(), alertId: widget.alertId);
    if (!mounted) return;
    setState(() { _sel.clear(); _comment.clear(); _listKey = UniqueKey(); });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Symptômes enregistrés.')));
    if (widget.standalone) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<CardioApi>();
    final body = ListView(padding: const EdgeInsets.all(16), children: [
      if (!widget.standalone) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Symptômes', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
      const Center(child: CircleAvatar(radius: 32, backgroundColor: Color(0x1AE5243B), child: Icon(Icons.assignment_outlined, size: 32, color: C.red))),
      const SizedBox(height: 8),
      const Center(child: Text("Décrivez ce que vous ressentez au moment de l'alerte.", textAlign: TextAlign.center, style: TextStyle(color: C.muted))),
      const SectionLabel('Symptômes (plusieurs choix possibles)'),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final s in _all)
          FilterChip(label: Text(s), selected: _sel.contains(s), onSelected: (v) => setState(() => v ? _sel.add(s) : _sel.remove(s))),
      ]),
      const SectionLabel('Commentaire (optionnel)'),
      TextField(controller: _comment, maxLines: 3, decoration: const InputDecoration(hintText: 'Palpitations intenses et sensation de vertige pendant quelques minutes.')),
      const SizedBox(height: 14),
      FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      const SizedBox(height: 10),
      const DisclaimerNote(compact: true),
      if (!widget.standalone) ...[
        const SectionLabel('Mon journal'),
        AsyncView<List<SymptomEntry>>(
          key: _listKey,
          load: api.symptoms,
          builder: (c, l) => l.isEmpty
              ? const Text('Aucune entrée pour le moment.', style: TextStyle(color: C.muted))
              : Column(children: [
                  for (final e in l)
                    AppCard(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(fmtAgo(e.at), style: const TextStyle(fontSize: 12, color: C.muted)),
                      Text(e.symptoms.join(', '), style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (e.comment.isNotEmpty) Text(e.comment, style: const TextStyle(fontSize: 12.5)),
                    ])),
                ]),
        ),
      ],
    ]);
    return widget.standalone ? GScaffold(title: 'Ajouter des symptômes', body: body) : body;
  }
}
