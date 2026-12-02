import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../commun/presentation_connexion.dart';

/// Écran de connexion de l'espace « Assistant médical » (turquoise).
/// Pas d'inscription : le compte est créé par le médecin.
class SecretaryLoginScreen extends StatelessWidget {
  const SecretaryLoginScreen({super.key, required this.form});
  final Widget form;

  @override
  Widget build(BuildContext context) => LoginLayout(
        accent: C.teal,
        icon: Icons.headset_mic_outlined,
        form: form,
      );
}
