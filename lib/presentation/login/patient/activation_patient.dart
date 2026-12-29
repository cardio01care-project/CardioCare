import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/widgets.dart';
import '../../../data/auth/patient_activation_flow.dart';
import '../../../data/auth/patient_onboarding_api.dart';

// Preserve the existing production guard and the public constant used by login.
final patientActivationEnabled = PatientActivationFlow.enabled;

class PatientActivationScreen extends StatefulWidget {
  const PatientActivationScreen({super.key});

  @override
  State<PatientActivationScreen> createState() =>
      _PatientActivationScreenState();
}

class _PatientActivationScreenState extends State<PatientActivationScreen> {
  static const _storage =
      FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false));
  static const _storageKey = 'cardiocare.test.patient.activation.v1';
  static const _maxAge = Duration(hours: 24);
  final _name = TextEditingController();
  final _cin = TextEditingController();
  final _code = TextEditingController();
  final _email = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final PatientActivationFlow _flow = PatientActivationFlow(
    isLoggedOut: () => Supabase.instance.client.auth.currentSession == null,
  );
  VerifiedPatientIdentity? _proof;
  DateTime? _createdAt;
  String? _status, _error, _notice;
  bool _busy = false, _restored = false, _done = false, _otpSent = false;
  bool _cleanupPending = false;

  @override
  void initState() {
    super.initState();
    if (patientActivationEnabled) _run(_restore);
  }

  @override
  void dispose() {
    _flow.dispose();
    for (final c in [
      _name,
      _cin,
      _code,
      _email,
      _otp,
      _password,
      _confirm
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted || _busy || !patientActivationEnabled) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      if (Supabase.instance.client.auth.currentSession != null) {
        throw const OnboardingException(
            'Deconnectez le compte actuel avant activation.');
      }
      await action();
    } on OnboardingException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted)
        setState(() => _error =
            'Operation non confirmee. Verifiez la connexion ou le stockage securise.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final raw = await _storage.read(key: _storageKey);
    if (!mounted) return;
    if (raw != null) {
      try {
        final data = jsonDecode(raw);
        if (data is! Map) throw const FormatException();
        final date = DateTime.parse(data['created_at'] as String).toUtc();
        final age = DateTime.now().toUtc().difference(date);
        if (age.isNegative || age >= _maxAge) throw const FormatException();
        final email =
            PatientActivationFlow.normalizeEmail(data['email'] as String);
        final proof = VerifiedPatientIdentity.fromResponse(
          {
            'status': 'pending_approval',
            'request_id': data['request_id'],
            'activation_token': data['activation_token']
          },
        );
        _proof = proof;
        _createdAt = date;
        _email.text = email;
      } catch (_) {
        await _storage.delete(key: _storageKey);
        if (!mounted) return;
        _notice =
            'Preuve locale expiree ou invalide. Verifiez de nouveau votre identite.';
      }
    }
    if (!mounted) return;
    _restored = true;
    // Do not send an OTP automatically on resume.
    if (_proof != null && _email.text.isNotEmpty) await _refresh();
  }

  Future<void> _save() async {
    final proof = _proof!;
    await _storage.write(
        key: _storageKey,
        value: jsonEncode({
          'request_id': proof.requestId,
          'activation_token': proof.activationToken,
          'created_at': _createdAt!.toIso8601String(),
          'email': _email.text.trim().toLowerCase(),
        }));
  }

  VerifiedPatientIdentity _validProof() {
    final age = DateTime.now().toUtc().difference(_createdAt!);
    if (age.isNegative || age >= _maxAge) {
      throw const OnboardingException(
          'Preuve locale expiree. Recommencez la verification.');
    }
    return _proof!;
  }

  Future<void> _verify() async {
    final proof = await PatientOnboardingApi(Supabase.instance.client)
        .verifyIdentity(
          email: _email.text,
          fullName: _name.text.trim(),
          cin: _cin.text.trim(),
          temporaryCode: _code.text.trim(),
        )
        .timeout(const Duration(seconds: 30));
    if (!mounted) return;
    _proof = proof;
    _createdAt = DateTime.now().toUtc();
    _name.clear();
    _cin.clear();
    _code.clear();
    try {
      await _save();
    } catch (_) {
      throw const OnboardingException(
          'Identite verifiee mais sauvegarde securisee echouee. Restez sur cet ecran et actualisez.');
    }
    if (mounted)
      _notice = 'Identite verifiee. Actualisez pour suivre votre demande.';
  }

  Future<void> _refresh() async {
    final proof = _validProof();
    _status = null;
    final email = PatientActivationFlow.normalizeEmail(_email.text);
    final status = await _flow.progress(proof, email);
    if (!mounted) return;
    _status = status;
    if (status == 'unavailable' || status == 'pending_approval') {
      _flow.forgetSession();
      _otpSent = false;
      _otp.clear();
      _password.clear();
      _confirm.clear();
    }
    if (status != 'unavailable') await _save();
  }

  Future<void> _send() async {
    await _flow.sendOtp(_validProof(), _email.text);
    if (!mounted) return;
    _otpSent = true;
    _otp.clear();
    _notice = 'Code envoye. Consultez votre boite e-mail de test.';
  }

  Future<void> _verifyEmail() async {
    final status = await _flow.verifyOtp(_validProof(), _email.text, _otp.text);
    if (!mounted) return;
    _otp.clear();
    _otpSent = false;
    _status = status;
    _notice = 'Adresse e-mail verifiee.';
  }

  Future<void> _setPassword() async {
    final password = _password.text;
    if (password != _confirm.text) {
      throw const OnboardingException(
          'Les deux mots de passe doivent etre identiques.');
    }
    try {
      await _flow.setPassword(_validProof(), _email.text, password);
      if (mounted) {
        _status = 'ready';
        _notice = 'Mot de passe enregistre. Terminez maintenant l activation.';
      }
    } finally {
      if (mounted) {
        _password.clear();
        _confirm.clear();
      }
    }
  }

  Future<void> _activate() async {
    try {
      await _flow.activate(_validProof(), _email.text);
    } on OnboardingException {
      if (mounted) _status = null;
      throw const OnboardingException(
          'Activation non confirmee. Actualisez. Si la demande est indisponible, essayez la connexion avec votre mot de passe.');
    }
    if (!mounted) return;
    _done = true;
    _proof = null;
    _createdAt = null;
    _otp.clear();
    _password.clear();
    _confirm.clear();
    _email.clear();
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {
      if (mounted) {
        _cleanupPending = true;
        _notice =
            'Compte active. Effacement de la preuve locale non confirme; reessayez de l effacer.';
      }
    }
  }

  Future<void> _reset() async {
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Effacer la reprise locale ?'),
              content: const Text(
                  'Le compte et la demande serveur restent inchanges. Vous devrez verifier de nouveau votre identite.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Annuler')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Effacer')),
              ],
            ));
    if (!mounted || accepted != true) return;
    await _storage.delete(key: _storageKey);
    if (!mounted) return;
    _flow.forgetSession();
    _proof = null;
    _createdAt = null;
    _status = null;
    _otpSent = false;
    for (final c in [
      _email,
      _otp,
      _password,
      _confirm,
      _name,
      _cin,
      _code
    ]) {
      c.clear();
    }
  }

  Widget _field(TextEditingController controller, String label,
          {bool secret = false, TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
            controller: controller,
            enabled: !_busy,
            obscureText: secret,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: keyboard,
            decoration: InputDecoration(
                labelText: label, border: const OutlineInputBorder())),
      );

  Widget _button(String label, Future<void> Function() action) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ElevatedButton(
            onPressed: _busy ? null : () => _run(action), child: Text(label)),
      );

  String get _statusText => switch (_status) {
        'pending_approval' =>
          'Votre demande attend la validation de votre assistant medical.',
        'email_required' => 'Demande approuvee. Confirmez votre e-mail.',
        'password_required' =>
          'Demande approuvee. Creez votre mot de passe apres confirmation e-mail.',
        'ready' => 'Mot de passe deja enregistre. Terminez l activation.',
        'unavailable' =>
          'Demande indisponible : e-mail incorrect, preuve expiree, demande inactive ou deja activee. Verifiez votre e-mail. Si necessaire, contactez votre assistant.',
        _ => 'Actualisez pour connaitre l etat de votre demande.',
      };

  @override
  Widget build(BuildContext context) {
    final canOtp =
        {'email_required', 'password_required', 'ready'}.contains(_status);
    return PopScope(
        canPop: !_busy,
        child: GScaffold(
          title: 'Activer mon compte',
          body: ListView(padding: const EdgeInsets.all(20), children: [
            const Icon(Icons.verified_user_outlined, size: 64),
            const SizedBox(height: 20),
            if (!patientActivationEnabled)
              const Text('Activation indisponible dans cette version.')
            else if (_done) ...[
              const Text(
                  'Compte active. Connectez-vous avec votre e-mail et votre mot de passe.',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              if (_cleanupPending)
                _button('Effacer la preuve locale', () async {
                  await _storage.delete(key: _storageKey);
                  if (mounted) _cleanupPending = false;
                }),
            ] else if (!_restored) ...[
              const Text('Chargement de la reprise securisee.'),
              _button('Reessayer', _restore),
            ] else if (_proof == null) ...[
              const Text('Verification de votre identite',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),
              _field(_email, 'E-mail du compte patient',
                  keyboard: TextInputType.emailAddress),
              _field(_name, 'Nom complet'),
              _field(_cin, 'N° carte nationale'),
              _field(_code, 'Code temporaire', secret: true),
              _button('Verifier mon identite', _verify),
            ] else ...[
              const Text('Identite verifiee',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(_email.text),
              Text(_statusText),
              const SizedBox(height: 12),
              _button('Actualiser ma demande', _refresh),
              if (canOtp && !_flow.hasSession) ...[
                _button(
                    _otpSent
                        ? 'Renvoyer le code e-mail'
                        : 'Envoyer un code e-mail',
                    _send),
                _field(_otp, 'Code e-mail',
                    secret: true, keyboard: TextInputType.number),
                _button('Confirmer mon e-mail', _verifyEmail),
              ],
              if (_flow.hasSession && _status == 'password_required') ...[
                _field(_password, 'Mot de passe (6 caracteres minimum)',
                    secret: true),
                _field(_confirm, 'Confirmer le mot de passe', secret: true),
                _button('Enregistrer mon mot de passe', _setPassword),
              ],
              if (_flow.hasSession && _status == 'ready')
                _button('Terminer l activation', _activate),
              if (_flow.hasSession)
                _button('Demander une nouvelle session e-mail', () async {
                  _flow.forgetSession();
                  _otpSent = false;
                  _password.clear();
                  _confirm.clear();
                }),
              _button('Effacer la reprise locale', _reset),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child:
                      Text(_error!, style: const TextStyle(color: Colors.red))),
            if (_notice != null)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(_notice!)),
            OutlinedButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Retour a la connexion')),
          ]),
        ));
  }
}
