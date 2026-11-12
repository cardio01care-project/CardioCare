import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/widgets.dart';
import '../../state/app_state.dart';

class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen(
      {super.key,
      this.email = '',
      this.recovery = false,
      this.invalidLink = false});
  final String email;
  final bool recovery;
  final bool invalidLink;

  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final _form = GlobalKey<FormState>();
  late final _input = TextEditingController(text: widget.email);
  final _confirmation = TextEditingController();
  bool _busy = false, _sent = false;
  bool _updated = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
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
        }
      } else {
        await state.resetPassword(_input.text);
        if (mounted) setState(() => _sent = true);
      }
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recovery = widget.recovery;
    return GScaffold(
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
                      onPressed: _busy
                          ? null
                          : () async {
                              final state = context.read<AppState>();
                              setState(() => _busy = true);
                              try {
                                await state.signOut();
                              } catch (_) {
                                if (mounted)
                                  setState(() => _error =
                                      'La déconnexion a échoué. Réessayez.');
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      child: const Text('Se reconnecter'),
                    ),
                    if (_error != null) Text(_error!),
                  ] else if (_sent) ...[
                    const Text(
                        'Si un compte correspond à cette adresse, vous recevrez un lien. Ouvrez-le sur cet appareil pour choisir votre nouveau mot de passe.'),
                    TextButton(
                        onPressed: () => widget.invalidLink
                            ? context.read<AppState>().dismissLinkError()
                            : Navigator.of(context).pop(),
                        child: const Text('Retour à la connexion')),
                  ] else ...[
                    if (!recovery)
                      Text(widget.invalidLink
                          ? 'Ce lien est invalide ou expiré. Demandez un nouveau lien et ouvrez-le sur cet appareil.'
                          : 'Saisissez l’adresse e-mail de votre compte pour recevoir le lien de réinitialisation.'),
                    TextFormField(
                      controller: _input,
                      enabled: !_busy,
                      obscureText: recovery,
                      keyboardType: recovery
                          ? TextInputType.visiblePassword
                          : TextInputType.emailAddress,
                      decoration: InputDecoration(
                          labelText:
                              recovery ? 'Nouveau mot de passe' : 'E-mail'),
                      validator: (value) {
                        if (recovery)
                          return (value ?? '').length < 6
                              ? 'Saisissez au moins 6 caractères.'
                              : null;
                        return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch((value ?? '').trim())
                            ? null
                            : 'Saisissez une adresse e-mail valide.';
                      },
                    ),
                    if (recovery) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                          controller: _confirmation,
                          enabled: !_busy,
                          obscureText: true,
                          decoration: const InputDecoration(
                              labelText: 'Confirmer le mot de passe'),
                          validator: (value) => value == _input.text
                              ? null
                              : 'Les mots de passe doivent être identiques.'),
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
                            : 'Envoyer le lien')),
                    if (widget.invalidLink)
                      TextButton(
                          onPressed: _busy
                              ? null
                              : context.read<AppState>().dismissLinkError,
                          child: const Text('Retour à la connexion')),
                  ],
                ]))),
      ]),
    );
  }
}
