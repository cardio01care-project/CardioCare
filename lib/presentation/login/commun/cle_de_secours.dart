import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/widgets.dart';

class RecoveryKeyScreen extends StatefulWidget {
  const RecoveryKeyScreen({super.key, required this.email});
  final String email;
  @override
  State<RecoveryKeyScreen> createState() => _RecoveryKeyScreenState();
}

class _RecoveryKeyScreenState extends State<RecoveryKeyScreen> {
  final form = GlobalKey<FormState>();
  late final login = TextEditingController(text: widget.email);
  final code = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    login.dispose();
    code.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final client = context.read<SupabaseClient?>();
      if (client == null) throw StateError('Service indisponible');
      final res = await client.functions.invoke('reset-with-code', body: {
        'login': login.text.trim(),
        'code': code.text.trim(),
        'new_password': password.text,
      });
      if (!mounted) return;
      password.clear();
      code.clear();
      await showRecoveryCode(context, res.data['new_code'] as String);
      if (mounted) Navigator.pop(context);
    } on FunctionException catch (e) {
      if (mounted)
        setState(() => error = e.details is Map && e.details['error'] is String
            ? e.details['error'] as String
            : 'La récupération est indisponible.');
    } catch (_) {
      if (mounted)
        setState(
            () => error = 'Impossible de joindre le service de récupération.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: GScaffold(
        title: 'Mot de passe oublié',
        body: ListView(padding: const EdgeInsets.all(20), children: [
          AppCard(
              child: Form(
                  key: form,
                  child: Column(children: [
                    const Text(
                        'Utilisez le code de récupération que vous avez conservé.'),
                    TextFormField(
                        controller: login,
                        enabled: !busy,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                            labelText: 'Adresse e-mail du compte'),
                        validator: (v) => (v ?? '').contains('@')
                            ? null
                            : 'Saisissez votre adresse e-mail.'),
                    TextFormField(
                        controller: code,
                        enabled: !busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                            labelText: 'Code de récupération'),
                        validator: (v) => RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(
                                (v ?? '').replaceAll(RegExp(r'[-\s]'), ''))
                            ? null
                            : 'Saisissez les six groupes de quatre caractères du code.'),
                    TextFormField(
                        controller: password,
                        enabled: !busy,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'Nouveau mot de passe'),
                        validator: (v) => (v ?? '').length >= 6
                            ? null
                            : 'Saisissez au moins 6 caractères.'),
                    if (error != null)
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    const SizedBox(height: 16),
                    FilledButton(
                        onPressed: busy ? null : _reset,
                        child: const Text('Réinitialiser le mot de passe')),
                  ]))),
        ]),
      ));
}

class RecoveryEnrollment extends StatefulWidget {
  const RecoveryEnrollment({super.key, required this.child});
  final Widget child;
  @override
  State<RecoveryEnrollment> createState() => _RecoveryEnrollmentState();
}

class _RecoveryEnrollmentState extends State<RecoveryEnrollment> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) issueRecoveryKey(context, regenerate: false);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class RegenerateRecoveryKey extends StatefulWidget {
  const RegenerateRecoveryKey({super.key});
  @override
  State<RegenerateRecoveryKey> createState() => _RegenerateRecoveryKeyState();
}

class _RegenerateRecoveryKeyState extends State<RegenerateRecoveryKey> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.key),
        title: const Text('Générer un nouveau code de récupération'),
        subtitle: const Text('Ce code remplacera votre ancien code.'),
        onTap: busy
            ? null
            : () async {
                setState(() => busy = true);
                try {
                  await issueRecoveryKey(context, regenerate: true);
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
      );
}

Future<void> issueRecoveryKey(BuildContext context, {required bool regenerate}) async {
  final client = context.read<SupabaseClient?>();
  if (client == null) return;
  try {
    final code = await client
        .rpc('issue_recovery_key', params: {'regenerate': regenerate});
    if (context.mounted && code is String) await showRecoveryCode(context, code);
  } catch (_) {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Code de récupération indisponible. Réessayez depuis votre profil.'),
      ));
  }
}

Future<void> showRecoveryCode(BuildContext context, String code) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('Votre code de récupération'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              SelectableText(code),
              const SizedBox(height: 12),
              const Text(
                  'Gardez ce code en lieu sûr. Il vous permettra de choisir un nouveau mot de passe sans e-mail.'),
            ]),
            actions: [
              TextButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: code)),
                  child: const Text('Copier')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('J’ai noté mon code')),
            ],
          )),
    );
