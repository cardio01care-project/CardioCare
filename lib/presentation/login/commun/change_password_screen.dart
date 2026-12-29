import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/widgets.dart';
import '../../../state/app_state.dart';

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _fields = List.generate(3, (_) => TextEditingController());
  final _hidden = [true, true, true];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final state = context.read<AppState>();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? failure;
    try {
      await state.changePassword(_fields[0].text, _fields[1].text);
    } on AuthException catch (e) {
      failure = switch (e.code) {
        'invalid_credentials' || 'current_password_invalid' =>
          'Ancien mot de passe incorrect.',
        'same_password' => 'Choisissez un mot de passe différent de l’ancien.',
        'weak_password' => 'Choisissez un mot de passe plus fort.',
        'reauthentication_needed' => 'Reconnectez-vous avant de réessayer.',
        _ => 'Modification refusée. Veuillez réessayer.',
      };
    } catch (_) {
      failure = 'Modification non confirmée. Vérifiez votre connexion.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure;
    });
    if (failure == null) {
      for (final field in _fields) {
        field.clear();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mot de passe modifié avec succès.')),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    const labels = [
      'Ancien mot de passe',
      'Nouveau mot de passe',
      'Confirmer le nouveau mot de passe',
    ];
    return GScaffold(
      title: 'Changer le mot de passe',
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: TextFormField(
                controller: _fields[i],
                enabled: !_busy,
                obscureText: _hidden[i],
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: labels[i],
                  errorMaxLines: 2,
                  suffixIcon: IconButton(
                    tooltip: _hidden[i] ? 'Afficher' : 'Masquer',
                    icon: Icon(_hidden[i] ? Icons.visibility : Icons.visibility_off),
                    onPressed: _busy ? null : () => setState(() => _hidden[i] = !_hidden[i]),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return 'Champ obligatoire.';
                  if (i == 1) {
                    final error = AppState.validateNewPassword(value);
                    if (error != null) return error;
                    if (value == _fields[0].text) {
                      return 'Choisissez un mot de passe différent de l’ancien.';
                    }
                  }
                  if (i == 2 && value != _fields[1].text) {
                    return 'Les mots de passe ne correspondent pas.';
                  }
                  return null;
                },
              ),
            ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Modifier le mot de passe'),
          ),
        ]),
      ),
    );
  }
}
