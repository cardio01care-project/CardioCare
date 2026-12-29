import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets.dart';
import '../../data/auth/patient_onboarding_api.dart';
import '../../data/secretary_store.dart';
import '../../state/app_state.dart';

class SendCodeScreen extends StatefulWidget {
  const SendCodeScreen({super.key, this.onboarding});

  final PatientOnboardingApi? onboarding;

  @override
  State<SendCodeScreen> createState() => _SendCodeScreenState();
}

class _SendCodeScreenState extends State<SendCodeScreen> {
  final _cooldown = <String, DateTime>{};
  Timer? _timer;
  String? _selectedId, _notice;
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown(String requestId) {
    _cooldown[requestId] = DateTime.now().add(const Duration(seconds: 60));
    _timer ??= Timer.periodic(const Duration(seconds: 1), (timer) {
      final now = DateTime.now();
      setState(() => _cooldown.removeWhere((_, until) => !until.isAfter(now)));
      if (_cooldown.isEmpty) {
        timer.cancel();
        _timer = null;
      }
    });
  }

  Future<void> _send(SecPatient patient) async {
    final requestId = patient.requestId;
    final patientName = patient.name.trim();
    if (_busy || requestId == null ||
        (_cooldown[requestId]?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    final state = context.read<AppState>();
    final store = context.read<SecretaryStore>();
    final actor = state.user?.id;
    final version = state.permissionsVersion;
    final generation = state.authorizedGeneration;
    if (actor == null || version == null || store.userId != actor ||
        !store.officialMode || state.isOfflineAuthorized) {
      return;
    }
    bool current() => mounted &&
        state.user?.id == actor &&
        state.permissionsVersion == version &&
        state.authorizedGeneration == generation;

    setState(() {
      _busy = true;
      _sent = false;
      _notice = null;
    });
    try {
      if (!await state.canSync(actor, version) || !current()) {
        if (current()) setState(() => _notice = 'Autorisation serveur non confirmée.');
        return;
      }
      final api = widget.onboarding ??
          PatientOnboardingApi(Supabase.instance.client);
      if (api.client.auth.currentUser?.id != actor) {
        if (current()) setState(() => _notice = 'Session assistant incorrecte.');
        return;
      }
      final result = await api.reissuePatientCode(requestId: requestId);
      if (!current()) return;
      _startCooldown(requestId);
      setState(() {
        _sent = result.deliveryStatus == 'sent';
        _notice = switch (result.deliveryStatus) {
          'sent' => 'Code envoyé au patient $patientName.',
          'timeout' => 'Délai d’envoi dépassé. Vérifiez la réception avant de réessayer.',
          _ => 'E-mail non envoyé. Veuillez réessayer plus tard.',
        };
      });
    } on OnboardingException catch (error) {
      if (current()) {
        if (error.applySendCooldown) _startCooldown(requestId);
        setState(() => _notice = error.message);
      }
    } catch (_) {
      if (current()) setState(() => _notice = 'Envoi non confirmé. Vérifiez le dossier avant de réessayer.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SecretaryStore>();
    final state = context.watch<AppState>();
    final patients = store.patients.where((p) =>
        p.requestId != null && p.state == PatientState.pending &&
        (p.onboardingStatus == 'pending_identity' || p.onboardingStatus == 'expired'));
    final selected = patients.where((p) => p.requestId == _selectedId).firstOrNull;
    final until = _cooldown[selected?.requestId];
    final coolingDown = until?.isAfter(DateTime.now()) ?? false;
    final canSend = !_busy && !coolingDown && selected != null &&
        store.officialMode && !state.isOfflineAuthorized;

    return GScaffold(
      title: 'Envoyer un code d’accès',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!store.officialMode || state.isOfflineAuthorized)
          const Text('Une connexion et un compte Assistant officiel sont nécessaires.')
        else if (patients.isEmpty)
          const Text('Aucun dossier à rééditer.')
        else ...[
          Autocomplete<SecPatient>(
            displayStringForOption: (p) => p.name,
            optionsBuilder: (value) {
              final query = value.text.trim().toLowerCase();
              return patients.where((p) =>
                  p.name.toLowerCase().contains(query));
            },
            onSelected: (p) => setState(() {
              _selectedId = p.requestId;
              _notice = null;
            }),
            fieldViewBuilder: (context, controller, focus, submitted) => TextField(
              controller: controller,
              focusNode: focus,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Rechercher un patient'),
              onChanged: (_) => setState(() {
                _selectedId = null;
                _notice = null;
              }),
              onSubmitted: (_) => submitted(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: canSend ? () => _send(selected) : null,
            child: Text(_busy ? 'Envoi en cours…' : 'Envoyer'),
          ),
        ],
        if (_notice != null)
          Semantics(
            liveRegion: true,
            child: Card(
              margin: const EdgeInsets.only(top: 16),
              color: _sent ? Colors.green.shade50 : Colors.red.shade50,
              child: ListTile(
                leading: Icon(
                  _sent ? Icons.check_circle : Icons.error,
                  color: _sent ? Colors.green.shade800 : Colors.red.shade800,
                ),
                title: Text(_notice!, style: TextStyle(
                  color: _sent ? Colors.green.shade900 : Colors.red.shade900,
                  fontWeight: FontWeight.w600,
                )),
              ),
            ),
          ),
      ]),
    );
  }
}
