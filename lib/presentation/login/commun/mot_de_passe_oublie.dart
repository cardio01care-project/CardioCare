import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../../data/models.dart';
import '../../../state/app_state.dart';
import 'nouveau_mot_de_passe.dart';

class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen(
      {super.key,
      this.email = '',
      this.recovery = false,
      this.invalidLink = false,
      this.role});
  final String email;
  final bool recovery;
  final bool invalidLink;

  /// Rôle (patient ou médecin) qui demande la réinitialisation : sert
  /// uniquement à choisir la couleur (rouge patient, violet médecin).
  final Role? role;

  /// Dernier rôle connu. La dernière étape (« Nouveau mot de passe ») est
  /// recréée par main.dart sans paramètre : on réutilise ce rôle pour garder
  /// la même couleur du début à la fin.
  static Role? _dernierRole;

  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final _form = GlobalKey<FormState>();
  late final _input = TextEditingController(text: widget.email);
  final _confirmation = TextEditingController();
  bool _busy = false, _sent = false;
  final _code = TextEditingController();
  Timer? _timer;
  int _seconds = 0;
  bool _updated = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.role != null) PasswordResetScreen._dernierRole = widget.role;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _input.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit({bool resend = false}) async {
    if (_busy || (resend ? _seconds > 0 : !_form.currentState!.validate()))
      return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final state = context.read<AppState>();
      if (widget.recovery) {
        await state.finishPasswordReset(_input.text);
        if (mounted) {
          _input.clear();
          _confirmation.clear();
          setState(() => _updated = true);
          PasswordResetScreen._dernierRole = null;
          await state.signOut();
        }
      } else if (_sent && !resend) {
        await state.verifyResetCode(_input.text, _code.text);
      } else {
        await state.resetPassword(_input.text);
        if (!mounted) return;
        _code.clear();
        setState(() {
          _sent = true;
          _seconds = 60;
        });
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
          setState(() => _seconds--);
          if (_seconds == 0) timer.cancel();
        });
      }
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retourConnexion() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().signOut();
    } catch (_) {
      if (mounted) setState(() => _error = 'La déconnexion a échoué. Réessayez.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recovery = widget.recovery;
    final role = widget.role ??
        (widget.invalidLink ? null : PasswordResetScreen._dernierRole);
    return Theme(
      data: buildTheme(accentFor(role), brightness: Theme.of(context).brightness),
      child: GScaffold(
      title: _updated
          ? 'Mot de passe mis à jour'
          : recovery
              ? 'Nouveau mot de passe'
              : 'Mot de passe oublié',
      body: ListView(padding: const EdgeInsets.all(20), children: [
        AppCard(
            child: Form(
                key: _form,
                child: Column(children: [
                  if (_updated) ...[
                    const Text(
                        'Vous pouvez vous reconnecter avec votre nouveau mot de passe.'),
                    FilledButton(
                      onPressed: _busy ? null : _retourConnexion,
                      child: const Text('Se reconnecter'),
                    ),
                    if (_error != null)
                      Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: C.crit, fontWeight: FontWeight.w600)),
                  ] else if (_sent) ...[
                    VerifyCodeForm(
                      email: _input.text.trim(),
                      controller: _code,
                      busy: _busy,
                      error: _error,
                      seconds: _seconds,
                      onVerify: () => _submit(),
                      onResend: () => _submit(resend: true),
                    ),
                  ] else ...[
                    if (recovery)
                      ChampsNouveauMotDePasse(
                        motDePasse: _input,
                        confirmation: _confirmation,
                        actif: !_busy,
                      )
                    else ...[
                      Text(widget.invalidLink
                          ? 'Ce lien est invalide ou expiré. Demandez un code par e-mail.'
                          : 'Saisissez l’adresse e-mail de votre compte pour recevoir un code à 6 chiffres.'),
                    TextFormField(
                      controller: _input,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'E-mail'),
                      validator: (value) {
                        return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch((value ?? '').trim())
                            ? null
                            : 'Saisissez une adresse e-mail valide.';
                      },
                    ),
                    ],
                    if (_error != null)
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    const SizedBox(height: 16),
                    FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: Text(recovery
                            ? 'Enregistrer le mot de passe'
                            : 'Envoyer le code')),
                    if (recovery)
                      TextButton(
                        onPressed: _busy ? null : _retourConnexion,
                        child: const Text('Retour à la connexion'),
                      ),
                    if (widget.invalidLink)
                      TextButton(
                          onPressed: _busy
                              ? null
                              : context.read<AppState>().dismissLinkError,
                          child: const Text('Retour à la connexion')),
                  ],
                ]))),
      ]),
    ));
  }
}

class VerifyCodeForm extends StatelessWidget {
  const VerifyCodeForm({
    super.key,
    required this.email,
    required this.controller,
    required this.busy,
    required this.error,
    required this.seconds,
    required this.onVerify,
    required this.onResend,
  });

  final String email;
  final TextEditingController controller;
  final bool busy;
  final String? error;
  final int seconds;
  final VoidCallback onVerify;
  final VoidCallback onResend;

  @override
  Widget build(BuildContext context) => Column(children: [
        Text(
            'Si un compte correspond à ${email}, vous recevrez un code. Vérifiez aussi vos spams.'),
        TextFormField(
          key: const ValueKey('reset-code'),
          controller: controller,
          enabled: !busy,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6)
          ],
          decoration:
              const InputDecoration(labelText: 'Code à 6 chiffres'),
          validator: (value) => (value ?? '').length == 6
              ? null
              : 'Saisissez les 6 chiffres du code.',
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: C.crit, fontWeight: FontWeight.w600),
            ),
          ),
        FilledButton(
            onPressed: busy ? null : onVerify,
            child: const Text('Vérifier le code')),
        TextButton(
            onPressed: busy || seconds > 0
                ? null
                : onResend,
            child: Text(seconds > 0
                ? 'Renvoyer le code dans $seconds s'
                : 'Renvoyer le code')),
      ]);
}
