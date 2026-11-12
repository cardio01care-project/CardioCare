import 'package:flutter/material.dart';

import '../../data/models.dart';
import 'commun/formulaire_connexion.dart';
import 'medecin/espace_medecin.dart';
import 'patient/espace_patient.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  Role _role = Role.patient;
  final _formKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final form = LoginForm(
      key: _formKey,
      role: _role,
      onRoleChanged: (role) => setState(() => _role = role),
    );
    return _role == Role.patient
        ? PatientLoginScreen(form: form)
        : DoctorLoginScreen(form: form);
  }
}
