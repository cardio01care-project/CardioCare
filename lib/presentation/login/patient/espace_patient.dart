import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../commun/presentation_connexion.dart';

class PatientLoginScreen extends StatelessWidget {
  const PatientLoginScreen({super.key, required this.form});
  final Widget form;

  @override
  Widget build(BuildContext context) => LoginLayout(
        accent: C.red,
        icon: Icons.favorite_rounded,
        form: form,
      );
}

class PatientRegisterFields extends StatelessWidget {
  const PatientRegisterFields(
      {super.key,
      required this.age,
      required this.sex,
      required this.conditions,
      required this.conditionInput,
      required this.consent,
      required this.onAgeChanged,
      required this.onSexChanged,
      required this.onAddCondition,
      required this.onRemoveCondition,
      required this.onConsentChanged});
  final int age;
  final String sex;
  final List<String> conditions;
  final TextEditingController conditionInput;
  final bool consent;
  final ValueChanged<int> onAgeChanged;
  final ValueChanged<String> onSexChanged, onAddCondition, onRemoveCondition;
  final ValueChanged<bool> onConsentChanged;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Age
        DropdownButtonFormField<int>(
          value: age,
          decoration: InputDecoration(
            label: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Âge '),
                  TextSpan(
                    text: '*',
                    style: TextStyle(color: C.red),
                  ),
                ],
              ),
            ),
          ),
          items: [
            for (var a = 1; a <= 110; a++)
              DropdownMenuItem(
                value: a,
                child: Text('$a ans'),
              ),
          ],
          onChanged: (v) {
            if (v != null) onAgeChanged(v);
          },
        ),

        const SizedBox(height: 14),

        // Sexe
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Sexe '),
              TextSpan(
                text: '*',
                style: TextStyle(color: C.red),
              ),
            ],
            style: const TextStyle(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),

        Row(
          children: [
            for (final s in const [
              'Homme',
              'Femme',
            ])
              Expanded(
                child: RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    s,
                    style: const TextStyle(
                      fontSize: 13,
                    ),
                  ),
                  value: s,
                  groupValue: sex,
                  onChanged: (v) {
                    if (v != null) onSexChanged(v);
                  },
                ),
              ),
          ],
        ),

        const Text(
          'Pathologies (optionnel)',
          style: TextStyle(
            fontWeight: FontWeight.w700,
          ),
        ),

        const SizedBox(height: 6),

        Wrap(
          spacing: 8,
          children: [
            for (final c in conditions)
              InputChip(
                label: Text(c),
                onDeleted: () {
                  onRemoveCondition(c);
                },
              ),
          ],
        ),

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: conditionInput,
                decoration: const InputDecoration(
                  hintText: 'Ajouter une pathologie',
                ),
              ),
            ),
            IconButton(
              icon: const Icon(
                Icons.add_circle_rounded,
              ),
              color: C.red,
              onPressed: () {
                final v = conditionInput.text.trim();

                if (v.isNotEmpty) {
                  onAddCondition(v);
                  conditionInput.clear();
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Consentement patient
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: consent,
          onChanged: (v) {
            onConsentChanged(v ?? false);
          },
          title: Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text:
                      'Je consens au partage de mes données de santé cardiaque avec mon médecin pour le suivi et les alertes. ',
                ),
                TextSpan(
                  text: '*',
                  style: TextStyle(color: C.red),
                ),
              ],
            ),
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      ]);
}
