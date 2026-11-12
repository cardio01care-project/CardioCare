import 'package:flutter/material.dart';

class ChampsNouveauMotDePasse extends StatelessWidget {
  const ChampsNouveauMotDePasse({
    super.key,
    required this.motDePasse,
    required this.confirmation,
    required this.actif,
  });

  final TextEditingController motDePasse;
  final TextEditingController confirmation;
  final bool actif;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          TextFormField(
            controller: motDePasse,
            enabled: actif,
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            decoration: const InputDecoration(labelText: 'Nouveau mot de passe'),
            validator: (value) => (value ?? '').length < 6
                ? 'Saisissez au moins 6 caractères.'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: confirmation,
            enabled: actif,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Confirmer le mot de passe'),
            validator: (value) => value == motDePasse.text
                ? null
                : 'Les mots de passe doivent être identiques.',
          ),
        ],
      );
}
