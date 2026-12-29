import '../../../data/auth/password_rules.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_config.dart';
import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../../data/auth/secretary_activation_api.dart';
import '../commun/nouveau_mot_de_passe.dart';

final secretaryActivationEnabled = AppConfig.current.secretaryEnabled;

class SecretaryActivationScreen extends StatefulWidget {
  const SecretaryActivationScreen({
    super.key,
    this.email = '',
  });

  final String email;

  @override
  State<SecretaryActivationScreen> createState() =>
      _SecretaryActivationScreenState();
}

class _SecretaryActivationScreenState extends State<SecretaryActivationScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _form = GlobalKey<FormState>();

  late final _api = SecretaryActivationApi(
    url: AppConfig.current.url,
    publishableKey: AppConfig.current.publishableKey,
  );

  bool _busy = false;
  bool _sent = false;
  String? _error;
  SecretaryActivationStatus? _status;

  Timer? _timer;
  int _seconds = 0;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Operation impossible. Verifiez les informations '
              'et votre connexion, puis reessayez.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _send() => _run(() async {
        await _api.requestCode(_email.text);

        if (!mounted) return;

        _code.clear();

        setState(() {
          _sent = true;
          _seconds = 60;
        });

        _timer?.cancel();

        _timer = Timer.periodic(
          const Duration(seconds: 1),
          (timer) {
            if (!mounted) {
              timer.cancel();
              return;
            }

            setState(() => _seconds--);

            if (_seconds <= 0) timer.cancel();
          },
        );
      });

  Future<void> _verify() => _run(() async {
        final status = _api.hasVerifiedSession
            ? await _api.status()
            : await _api.verifyCode(_email.text, _code.text);

        if (!mounted) return;

        _code.clear();

        setState(() => _status = status);
      });

  Future<void> _finish() => _run(() async {
        if (_status == SecretaryActivationStatus.pendingPassword) {
          final password = _password.text;

          final error = passwordError(password);
          if (error != null || password != _confirmation.text) {
            setState(() {
              _error = error ?? 'Les mots de passe ne correspondent pas.';
            });
            return;
          }
        }

        await _api.finish(_password.text);

        if (!mounted) return;

        _password.clear();
        _confirmation.clear();

        setState(() {
          _status = SecretaryActivationStatus.activated;
        });

        await _api.close();
      });

  @override
  void dispose() {
    _timer?.cancel();

    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirmation.dispose();

    unawaited(_api.close());

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buildTheme(C.teal, brightness: Theme.of(context).brightness),
      child: GScaffold(
        title: 'Activer mon compte',
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            AppCard(
              child: Form(
                key: _form,
                child: Column(
                  children: [
                    const Icon(
                      Icons.headset_mic_outlined,
                      color: C.teal,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Assistant medical',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!secretaryActivationEnabled)
                      const Text('Service indisponible.')
                    else if (_status ==
                        SecretaryActivationStatus.activated) ...[
                      const Icon(
                        Icons.check_circle_outline,
                        color: C.teal,
                        size: 54,
                      ),
                      const Text(
                        'Votre compte est active. '
                        'Vous pouvez maintenant vous connecter.',
                        textAlign: TextAlign.center,
                      ),
                    ] else if (_status ==
                        SecretaryActivationStatus.unavailable) ...[
                      const Text(
                        'Compte non autorise. '
                        'Contactez votre medecin.',
                        textAlign: TextAlign.center,
                      ),
                    ] else if (_status ==
                        SecretaryActivationStatus.pendingPassword) ...[
                      const Text(
                        'Choisissez votre mot de passe personnel.',
                      ),
                      const SizedBox(height: 12),
                      ChampsNouveauMotDePasse(
                        motDePasse: _password,
                        confirmation: _confirmation,
                        actif: !_busy,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _finish,
                        child: const Text('Activer mon compte'),
                      ),
                    ] else if (_status == SecretaryActivationStatus.ready) ...[
                      const Text(
                        'Votre mot de passe est deja enregistre. '
                        'Terminez maintenant votre activation.',
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _finish,
                        child: const Text('Terminer activation'),
                      ),
                    ] else ...[
                      Text(
                        _sent
                            ? 'Si votre compte existe, vous recevrez '
                                'un code sur ${_email.text}.'
                            : 'Saisissez votre e-mail et le code recu '
                                'apres la creation de votre compte.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _email,
                        enabled: !_busy && !_api.hasVerifiedSession,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'E-mail',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (!_api.hasVerifiedSession)
                        TextField(
                          controller: _code,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          autofillHints: const [
                            AutofillHints.oneTimeCode,
                          ],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Code de verification',
                          ),
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _verify,
                        child: const Text('Verifier'),
                      ),
                      if (!_api.hasVerifiedSession)
                        TextButton(
                          onPressed: _busy || _seconds > 0 ? null : _send,
                          child: Text(
                            _seconds > 0
                                ? 'Renvoyer dans $_seconds s'
                                : 'Renvoyer le code',
                          ),
                        ),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: C.crit),
                        ),
                      ),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(),
                      ),
                    TextButton(
                      onPressed:
                          _busy ? null : () => Navigator.of(context).pop(),
                      child: const Text('Retour a la connexion'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
