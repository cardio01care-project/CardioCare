import '../../../data/auth/password_rules.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets.dart';
import '../../../data/auth/patient_account_activation_api.dart';
import '../../../data/auth/patient_onboarding_api.dart';
import '../../../data/models.dart';
import '../../../state/app_state.dart';

class PatientAccountActivationScreen extends StatefulWidget {
  const PatientAccountActivationScreen({super.key, this.api});

  final PatientAccountActivationApi? api;

  @override
  State<PatientAccountActivationScreen> createState() => _PatientAccountActivationScreenState();
}

class _PatientAccountActivationScreenState extends State<PatientAccountActivationScreen> {
  late final _api = widget.api ?? PatientAccountActivationApi();
  final _email = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _verified = false;
  bool _done = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    unawaited(_api.close());
    for (final controller in [_email, _otp, _password, _confirm]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      if (!_verified) {
        if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.text.trim()) ||
            !RegExp(r'^\d{6,10}$').hasMatch(_otp.text.trim())) {
          throw const OnboardingException('Saisissez votre e-mail et un code valide.');
        }
        await _api.verify(_email.text, _otp.text);
        if (mounted) setState(() => _verified = true);
      } else {
        final error = passwordError(_password.text);
        if (error != null) throw OnboardingException(error);
        if (_password.text != _confirm.text) {
          throw const OnboardingException('Les mots de passe ne correspondent pas.');
        }
        await _api.activate(_password.text);
        if (!mounted) return;
        setState(() => _done = true);
      }
    } on OnboardingException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _done) await _enterApp();
  }

  Future<void> _enterApp() async {
    if (_busy) return;
    final state = context.read<AppState>();
    setState(() { _busy = true; _error = null; });
    try {
      await state.signIn(_email.text.trim(), _password.text, Role.patient);
      if (!mounted) return;
      if (state.user?.role != Role.patient) {
        setState(() => _error = 'Connexion non confirmée. Revenez à la connexion.');
        return;
      }
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Connexion non confirmée. Revenez à la connexion.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => GScaffold(
        title: 'Activer mon compte',
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_done) ...[
              const Text('Votre compte est activé. Connectez-vous pour compléter votre profil.'),
              if (_error != null) Text(_error!),
              FilledButton(
                onPressed: _busy ? null : _enterApp,
                child: const Text('Accéder à mon espace'),
              ),
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Revenir à la connexion'),
              ),
            ] else ...[
              if (!_verified) ...[
                TextField(controller: _email, enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'E-mail')),
                const SizedBox(height: 10),
                TextField(controller: _otp, enabled: !_busy,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Code reçu par e-mail')),
                const SizedBox(height: 10),
              ] else ...[
                TextField(controller: _password, enabled: !_busy, obscureText: true,
                  decoration: const InputDecoration(labelText: 'Nouveau mot de passe')),
                const SizedBox(height: 10),
                TextField(controller: _confirm, enabled: !_busy, obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirmer le mot de passe')),
              ],
              if (_error != null) Text(_error!),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? 'Veuillez patienter…' :
                  _verified ? 'Activer mon compte' : 'Vérifier le code'),
              ),
            ],
          ],
        ),
      );
}
