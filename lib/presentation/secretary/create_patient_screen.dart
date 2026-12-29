import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/secretary_store.dart';
import '../../data/auth/patient_onboarding_api.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import 'secretary_widgets.dart';

/// Création officielle sur CardioCare-Test, ou démonstration isolée.
class CreatePatientScreen extends StatefulWidget {
  const CreatePatientScreen({super.key});
  @override
  State<CreatePatientScreen> createState() => _CreatePatientScreenState();
}

class _CreatePatientScreenState extends State<CreatePatientScreen> {
  final _email = TextEditingController();
  final _cin = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  CreatedPatientAccount? _official;
  String? _officialName;
  String? _officialOwner;
  int? _officialGeneration;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _cin, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _label(String text) => Text.rich(TextSpan(children: [
        TextSpan(text: '$text '),
        const TextSpan(text: '*', style: TextStyle(color: C.red)),
      ]));

  bool get _canCreate {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final cin = _cin.text.trim();
    return name.length >= 2 &&
        name.length <= 160 &&
        isValidPatientCin(cin) &&
        _validEmail(email);
  }

  bool _validEmail(String email) =>
      email.length <= 254 &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);

  Future<void> _create() async {
    if (_busy || _official != null) return;

    final name = _name.text.trim();
    final email = _email.text.trim().toLowerCase();
    final cin = _cin.text.trim();
    if (!_canCreate) {
      setState(() => _error = 'Renseignez le nom, le CIN et un e-mail valide.');
      return;
    }

    final state = context.read<AppState>();
    final store = context.read<SecretaryStore>();
    final actor = state.user;
    if (actor == null ||
        actor.role != Role.secretary ||
        actor.id != store.userId) {
      setState(() => _error = 'Compte assistant médical requis.');
      return;
    }

    if (state.isOfflineAuthorized) {
      setState(() => _error =
          'Connexion Internet nécessaire pour créer le compte officiel.');
      return;
    }

    if (!associatedPatientCloudEnabled) {
      setState(
          () => _error = 'Création serveur non activée dans cette version.');
      return;
    }

    final version = state.permissionsVersion;
    final generation = state.authorizedGeneration;
    if (version == null || generation == null || !store.loaded) {
      setState(() => _error = 'Attendez la vérification du compte.');
      return;
    }

    bool current() =>
        mounted &&
        state.user?.id == actor.id &&
        state.user?.role == Role.secretary &&
        !state.isOfflineAuthorized &&
        state.permissionsVersion == version &&
        state.authorizedGeneration == generation;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      if (!await state.canSync(actor.id, version) || !current()) {
        if (mounted) {
          setState(() => _error = 'Autorisation serveur non confirmée.');
        }
        return;
      }

      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != actor.id ||
          client.auth.currentSession?.user.id != actor.id) {
        throw const OnboardingException('Session assistant incorrecte.');
      }

      final result = await PatientOnboardingApi(client).createPatient(
        fullName: name,
        cin: cin,
        email: email,
      );

      if (!current()) return;
      setState(() {
        _official = result;
        _officialName = name;
        _officialOwner = actor.id;
        _officialGeneration = generation;
        _cin.clear();
      });

      try {
        await store.rememberCreatedPatient(
          id: result.patientId,
          requestId: result.requestId,
          name: name,
          email: email,
          stillCurrent: current,
        );
      } catch (_) {
        if (current()) {
          setState(() => _error =
              'Compte créé sur le serveur, mais cache local non confirmé.');
        }
      }
    } on OnboardingException catch (e) {
      if (current()) setState(() => _error = e.message);
    } catch (_) {
      if (current()) {
        setState(() =>
            _error = 'Opération non confirmée. Vérifiez avant de réessayer.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final official = _official;
    final showOfficial = state.user?.id == _officialOwner &&
        state.authorizedGeneration == _officialGeneration &&
        !state.isOfflineAuthorized;
    return GScaffold(
      title: 'Créer un compte patient',
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (official != null && showOfficial)
            ..._officialDone(official)
          else if (official != null)
            const Text('Session modifiée. Revenez à votre espace.')
          else
            ..._form(),
        ]),
      ),
    );
  }

  List<Widget> _form() => [
        const Center(
            child: Text('Informations du patient',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        const SizedBox(height: 16),
        TextField(
            controller: _email,
            onChanged: (_) => setState(() => _error = null),
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              label: _label('E-mail'),
              errorText: _email.text.isNotEmpty && !_validEmail(_email.text.trim())
                  ? 'Adresse e-mail invalide.'
                  : null,
            )),
        const SizedBox(height: 12),
        TextField(
          controller: _cin,
          onChanged: (_) => setState(() => _error = null),
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            label: _label('N° carte nationale'),
            errorText: _cin.text.isNotEmpty && !isValidPatientCin(_cin.text)
                ? 'Vérifiez le numéro saisi sur la carte nationale.'
                : null,
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
            controller: _name,
            onChanged: (_) => setState(() => _error = null),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              label: _label('Nom complet'),
              errorText: _name.text.isNotEmpty &&
                      (_name.text.trim().length < 2 || _name.text.trim().length > 160)
                  ? 'Le nom doit contenir de 2 à 160 caractères.'
                  : null,
            )),
        const SizedBox(height: 12),
        SecCard(
            child: Row(children: [
          const IconBadge(Icons.medical_services_outlined, C.teal, size: 38),
          const SizedBox(width: 10),
          Expanded(
              child: Text('Médecin rattaché : vérifié par le serveur')),
        ])),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!,
                  style: const TextStyle(
                      color: C.crit, fontWeight: FontWeight.w600))),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || !_canCreate ? null : _create,
          child: Text(_busy ? 'Vérification serveur...' : 'Créer le compte'),
        ),
      ];

  List<Widget> _officialDone(CreatedPatientAccount account) => [
        const Center(
          child: IconBadge(Icons.check_circle_rounded, C.ok, size: 72),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text('Compte créé pour ${_officialName ?? ""}',
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 4),
        const Center(
          child: Text('En attente de vérification du patient.',
              style: TextStyle(color: C.muted)),
        ),
        const SizedBox(height: 16),
        Text(switch (account.deliveryStatus) {
          'not_requested' => 'Envoyez le code depuis « Envoyer un code d’accès ».',
          'sent' => 'Code envoyé à ${account.maskedEmail}.',
          'timeout' =>
            'Compte créé, mais le délai d’envoi de l’e-mail a été dépassé. Vérifiez sa réception puis réessayez depuis « Envoyer un code d’accès » après 60 secondes.',
          _ =>
            'Compte créé, mais l’e-mail n’a pas pu être envoyé. Réessayez depuis « Envoyer un code d’accès » après 60 secondes.',
        }),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: C.crit)),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Terminer'),
        ),
      ];

}
