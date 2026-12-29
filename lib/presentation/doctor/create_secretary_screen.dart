import 'package:flutter/material.dart';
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
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final codeSent = await SecretaryAccounts(context.read<SupabaseClient?>())
          .create(name: name, email: email);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Compte en attente'),
          content: Text(codeSent
              ? 'Un code d’activation a été envoyé à $email. Le compte de $name reste inactif jusqu’à son activation.'
              : 'Le compte de $name est créé, mais l’envoi du code a échoué. L’assistant peut en demander un depuis l’écran d’activation.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Terminé')),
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
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'L’assistant confirme son email et choisit son propre mot de passe.',
              textAlign: TextAlign.center,
              style: TextStyle(color: C.muted),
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
