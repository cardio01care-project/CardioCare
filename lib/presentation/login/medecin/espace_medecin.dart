import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../commun/presentation_connexion.dart';

class DoctorLoginScreen extends StatelessWidget {
  const DoctorLoginScreen({super.key, required this.form});
  final Widget form;

  @override
  Widget build(BuildContext context) => LoginLayout(
        accent: C.purple,
        icon: Icons.medical_services_outlined,
        form: form,
      );
}

class DoctorRegisterFields extends StatelessWidget {
  const DoctorRegisterFields({super.key, required this.specialty});
  final TextEditingController specialty;

  @override
  Widget build(BuildContext context) => TextField(
        controller: specialty,
        decoration: const InputDecoration(
          labelText: 'Spécialité',
        ),
      );
}
