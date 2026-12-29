import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';
import '../../data/local/authorized_reads.dart';
import '../../state/app_state.dart';
import 'patient_shell.dart';

// Mounted inside the session-specific provider tree, before PatientShell.
class PatientProfileGate extends StatefulWidget {
  const PatientProfileGate({super.key, required this.patientId});
  final String patientId;

  @override
  State<PatientProfileGate> createState() => _PatientProfileGateState();
}

class _PatientProfileGateState extends State<PatientProfileGate> {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  String get _key =>
      'profile-complete-v1:${AppConfig.current.url}:${widget.patientId}';
  final _phone = TextEditingController();
  final _conditions = TextEditingController();
  DateTime? _birth;
  String? _sex, _error;
  bool _none = false, _saving = false;
  late Future<bool> _status;

  @override
  void initState() {
    super.initState();
    _status = _check();
  }

  @override
  void dispose() {
    _phone.dispose();
    _conditions.dispose();
    super.dispose();
  }

  // Cache only completion, never the medical fields. A storage failure must
  // not turn a confirmed online save into a failed save.
  Future<void> _remember(bool complete) async {
    try {
      if (complete) {
        await _storage.write(key: _key, value: '1');
      } else {
        await _storage.delete(key: _key);
      }
    } catch (_) {
      // The next login may require an online check.
    }
  }

  Future<bool> _check() async {
    final state = context.read<AppState>();
    final client = context.read<SupabaseClient?>();
    final id = widget.patientId;
    if (client == null || client.auth.currentUser?.id != id) {
      throw StateError('Session indisponible');
    }
    if (!state.isOfflineAuthorized) {
      try {
        final row = await client
            .from('patient_profiles')
            .select('patient_id')
            .eq('patient_id', id)
            .maybeSingle()
            .timeout(const Duration(seconds: 15));
        if (!mounted || state.user?.id != id) return false;
        final complete = row?['patient_id'] == id;
        await _remember(complete);
        return complete;
      } catch (e) {
        if (!transportFailure(e)) rethrow;
      }
    }
    if (mounted &&
        state.user?.id == id &&
        await _storage.read(key: _key) == '1') {
      return true;
    }
    throw StateError('Connexion requise');
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _birth,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: 'Date de naissance',
    );
    if (mounted && date != null) setState(() => _birth = date);
  }

  Future<void> _save() async {
    if (_saving) return;
    final birth = _birth;
    final phone = _phone.text.replaceAll(RegExp(r'[\s().-]'), '');
    final conditions = _none ? 'Aucune' : _conditions.text.trim();
    if (birth == null || birth.isAfter(DateTime.now())) {
      setState(() => _error = 'Choisissez une date de naissance valide.');
      return;
    }
    if (_sex == null) {
      setState(() => _error = 'Sélectionnez votre sexe.');
      return;
    }
    if (!RegExp(r'^[+]?[0-9]{8,15}$').hasMatch(phone)) {
      setState(() => _error = 'Saisissez un téléphone de 8 à 15 chiffres.');
      return;
    }
    if (conditions.isEmpty || conditions.runes.length > 1000) {
      setState(() => _error =
          'Indiquez vos maladies connues (1 000 caractères maximum) ou cochez « Aucune ».');
      return;
    }
    final state = context.read<AppState>();
    final client = context.read<SupabaseClient?>();
    final id = widget.patientId;
    if (state.isOfflineAuthorized ||
        state.user?.id != id ||
        client == null ||
        client.auth.currentUser?.id != id) {
      setState(
          () => _error = 'Reconnectez-vous pour enregistrer votre profil.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final row = await client
          .from('patient_profiles')
          .upsert({
            'patient_id': id,
            'birth_date': DateFormat('yyyy-MM-dd', 'en').format(birth),
            'sex': _sex,
            'phone': phone,
            'conditions': conditions,
          })
          .select('patient_id')
          .single()
          .timeout(const Duration(seconds: 15));
      if (row['patient_id'] != id) throw StateError('Profil non confirmé');
      if (!mounted || state.user?.id != id) return;
      await _remember(true);
      if (mounted && state.user?.id == id) {
        setState(() => _status = Future.value(true));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Enregistrement non confirmé. Vérifiez votre connexion et réessayez.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _status,
        builder: (context, snapshot) {
          if (snapshot.data == true) return const PatientShell();
          return Scaffold(
            appBar: AppBar(title: const Text('Compléter mon profil')),
            body: SafeArea(
                child: ListView(padding: const EdgeInsets.all(20), children: [
              if (snapshot.connectionState != ConnectionState.done) ...[
                const LinearProgressIndicator(),
                const Text('Vérification du profil…'),
              ] else if (snapshot.hasError) ...[
                const Text(
                    'Impossible de vérifier votre profil. Vérifiez votre connexion.'),
                FilledButton(
                    onPressed: () => setState(() => _status = _check()),
                    child: const Text('Réessayer')),
              ] else ...[
                const Text('Tous les champs sont obligatoires.'),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today),
                  onPressed: _saving ? null : _pickDate,
                  label: Text(_birth == null
                      ? 'Date de naissance'
                      : 'Date de naissance : ${DateFormat('dd/MM/yyyy').format(_birth!)}'),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Sexe'),
                  items: const [
                    DropdownMenuItem(value: 'Homme', child: Text('Homme')),
                    DropdownMenuItem(value: 'Femme', child: Text('Femme')),
                  ],
                  onChanged:
                      _saving ? null : (value) => setState(() => _sex = value),
                ),
                const SizedBox(height: 16),
                TextField(
                    controller: _phone,
                    enabled: !_saving,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Téléphone')),
                const SizedBox(height: 16),
                TextField(
                    controller: _conditions,
                    enabled: !_saving && !_none,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 1000,
                    decoration:
                        const InputDecoration(labelText: 'Maladies connues')),
                CheckboxListTile(
                    title: const Text('Aucune'),
                    value: _none,
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _none = v == true)),
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                if (_saving) const LinearProgressIndicator(),
                FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving
                        ? 'Enregistrement…'
                        : 'Enregistrer mon profil')),
              ],
              TextButton(
                  onPressed:
                      _saving ? null : () => context.read<AppState>().signOut(),
                  child: const Text('Se déconnecter')),
            ])),
          );
        },
      );
}
