import 'package:flutter/material.dart';
import '../../core/widgets.dart';

class ThresholdsInfoScreen extends StatelessWidget {
  const ThresholdsInfoScreen({super.key});

  @override
  Widget build(BuildContext context) => GScaffold(
    title: 'Seuils cardiaques',
    body: const Center(child: Text('Seuils personnalises non disponibles.')),
  );
}
