import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/secretary_accounts.dart';

/// Le médecin crée le compte de son assistant(e) médical(e).
class CreateSecretaryScreen extends StatefulWidget {
  const CreateSecretaryScreen({super.key});
  @override
  State<CreateSecretaryScreen> createState() => _CreateSecretaryScreenState();
}

class _CreateSecretaryScreenState extends State<CreateSecretaryScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _hide = false, _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _pass.text = _generate();
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  static String _generate() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
  }

  Future<void> _create() async {
    final name = _name.text.trim(), email = _email.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Saisissez le nom complet.');
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Saisissez une adresse e-mail valide.');
      return;
    }
    if (_pass.text.length < 8) {
      setState(() =>
          _error = 'Le mot de passe doit contenir au moins 8 caractères.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await SecretaryAccounts(context.read<SupabaseClient?>())
          .create(name: name, email: email, password: _pass.text);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Compte créé'),
          content: Text(
              'Transmettez ces identifiants à $name :\n\nE-mail : $email\nMot de passe : ${_pass.text}\n\nElle se connecte avec le rôle « Assistant médical ». Conseillez-lui de changer son mot de passe.'),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(
                  text: 'E-mail : $email\nMot de passe : ${_pass.text}')),
              child: const Text('Copier'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('Terminé')),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => GScaffold(
        title: 'Ma secrétaire',
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Center(
              child: CircleAvatar(
                  radius: 38,
                  backgroundColor: Color(0x1A6D3FE0),
                  child: Icon(Icons.headset_mic_outlined,
                      size: 38, color: C.purple))),
          const SizedBox(height: 10),
          const Center(
              child: Text('Créer un compte assistant médical',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900))),
          const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                  'Votre assistant(e) gère les comptes patients, les codes d’invitation et les alertes administratives. Il/elle n’a accès à aucune donnée médicale.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: C.muted))),
          TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom complet')),
          const SizedBox(height: 12),
          TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail')),
          const SizedBox(height: 12),
          TextField(
            controller: _pass,
            obscureText: _hide,
            decoration: InputDecoration(
              labelText: 'Mot de passe temporaire',
              suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    tooltip: 'Générer',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () => setState(() => _pass.text = _generate())),
                IconButton(
                    icon: Icon(_hide
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined),
                    onPressed: () => setState(() => _hide = !_hide)),
              ]),
            ),
          ),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: const TextStyle(
                        color: C.crit, fontWeight: FontWeight.w600))),
          const SizedBox(height: 16),
          FilledButton.icon(
              icon: const Icon(Icons.check_rounded),
              onPressed: _loading ? null : _create,
              label: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white))
                  : const Text('Créer le compte')),
        ]),
      );
}
