import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/models.dart';

class ThresholdsScreen extends StatefulWidget {
  const ThresholdsScreen({super.key, required this.patient});
  final Patient patient;
  @override
  State<ThresholdsScreen> createState() => _ThresholdsScreenState();
}

class _ThresholdsScreenState extends State<ThresholdsScreen> {
  late Thresholds _t = widget.patient.thresholds;
  bool _saving = false;

  Future<void> _save() async {
    if (_t.low >= _t.high) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Le seuil bas doit être inférieur au seuil haut.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<CardioApi>().setThresholds(widget.patient.id, _t);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Seuils enregistrés.')));
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Enregistrement impossible. Réessayez.")));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => GScaffold(
        title: 'Seuils personnalisés',
        subtitle: 'Définir les seuils de détection pour ${widget.patient.name}',
        body: ListView(padding: const EdgeInsets.all(16), children: [
          AppCard(color: C.blue.withOpacity(.07), child: const Row(children: [
            Icon(Icons.info_rounded, color: C.blue), SizedBox(width: 10),
            Expanded(child: Text('Ces seuils sont appliqués uniquement pour ce patient et génèrent des alertes automatiques. Les valeurs par défaut sont pédagogiques ; seul un médecin peut fixer des seuils adaptés.', style: TextStyle(fontSize: 12.5))),
          ])),
          const SectionLabel('Seuil bas (bradycardie)'),
          NumStepper(value: _t.low, unit: 'BPM', min: 30, max: 100, onChanged: (v) => setState(() => _t = _t.copyWith(low: v))),
          const SectionLabel('Seuil haut (tachycardie)'),
          NumStepper(value: _t.high, unit: 'BPM', min: 90, max: 220, onChanged: (v) => setState(() => _t = _t.copyWith(high: v))),
          const SectionLabel('Durée minimale'),
          NumStepper(value: _t.minDurationS, unit: 'secondes', min: 5, max: 600, onChanged: (v) => setState(() => _t = _t.copyWith(minDurationS: v))),
          const SizedBox(height: 22),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => setState(() => _t = const Thresholds()), child: const Text('Réinitialiser'))),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(onPressed: _saving ? null : _save, child: const Text('Enregistrer'))),
          ]),
        ]),
      );
}
