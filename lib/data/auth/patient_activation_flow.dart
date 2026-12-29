import 'password_rules.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'patient_onboarding_api.dart';

/// Associated-patient activation with an isolated session.
class PatientActivationFlow {
  PatientActivationFlow({
    required this.isLoggedOut,
    http.Client? transport,
    String? url,
    String? publishableKey,
  })  : _http = transport ?? http.Client(),
        _base = associatedPatientBackendUri(url ?? associatedPatientBackendUrl),
        _publicKey = publishableKey ?? associatedPatientPublishableKey;

  static final enabled = associatedPatientCloudEnabled;
  static const _allowed = {'email_required', 'password_required', 'ready'};
  final bool Function() isLoggedOut;
  final http.Client _http;
  final Uri? _base;
  final String _publicKey;
  bool _closed = false;
  String? _token, _requestId, _email, _userId;
  DateTime? _lastSend;

  bool get hasSession => _token != null;

  void forgetSession() {
    _token = null;
    _requestId = null;
    _email = null;
    _userId = null;
  }

  void dispose() {
    _closed = true;
    forgetSession();
    _http.close();
  }

  void _guard() {
    if (_closed ||
        _base == null ||
        _publicKey.isEmpty ||
        !isLoggedOut()) {
      throw const OnboardingException(
        'Activation indisponible. Verifiez la configuration et deconnectez le compte actuel.',
      );
    }
  }

  static String normalizeEmail(String email) {
    final value = email.trim().toLowerCase();
    if (value.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)) {
      throw const OnboardingException('Adresse e-mail invalide.');
    }
    return value;
  }

  Future<Map<String, dynamic>> _call(String method, String path,
      {Map<String, dynamic>? body, String? token, bool emptyOk = false}) async {
    _guard();
    try {
      final request = http.Request(method, _base!.resolve(path))
        ..followRedirects = false
        ..headers.addAll({
          'apikey': _publicKey,
          if (token != null) 'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        });
      if (body != null) request.body = jsonEncode(body);
      final response = await (() async {
        final streamed = await _http.send(request);
        return http.Response.fromStream(streamed);
      })()
          .timeout(const Duration(seconds: 30));
      _guard();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 && token != null) {
          forgetSession();
          throw const OnboardingException(
              'Session expiree. Demandez un nouveau code e-mail.');
        }
        if (response.statusCode == 429) {
          throw const OnboardingException(
              'Trop de demandes. Patientez avant de reessayer.');
        }
        if (path == '/auth/v1/verify') {
          throw const OnboardingException('Code e-mail refuse ou expire.');
        }
        if (method == 'PUT' && path == '/auth/v1/user') {
          throw const OnboardingException(
              'Mot de passe non confirme. Actualisez avant de reessayer.');
        }
        throw const OnboardingException(
            'Operation refusee ou non confirmee. Verifiez son etat.');
      }
      if (emptyOk) return <String, dynamic>{};
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) {
        throw const OnboardingException('Reponse serveur invalide.');
      }
      return data;
    } on OnboardingException {
      rethrow;
    } catch (_) {
      // Never expose request bodies, tokens, passwords or raw server errors.
      throw const OnboardingException(
          'Connexion interrompue ou resultat inconnu. Actualisez avant de reessayer.');
    }
  }

  Map<String, dynamic> _proof(VerifiedPatientIdentity proof) => {
        'request_id': proof.requestId,
        'activation_token': proof.activationToken,
      };

  Future<String> progress(VerifiedPatientIdentity proof, String email) async {
    final data = await _call(
        'POST', '/functions/v1/patient-activation-progress',
        body: {..._proof(proof), 'email': normalizeEmail(email)});
    final status = data['status'];
    if (status is! String ||
        !{
          'pending_approval',
          'email_required',
          'password_required',
          'ready',
          'unavailable'
        }.contains(status)) {
      throw const OnboardingException('Statut serveur inconnu.');
    }
    return status;
  }

  Future<void> sendOtp(VerifiedPatientIdentity proof, String email) async {
    final normalized = normalizeEmail(email);
    if (!_allowed.contains(await progress(proof, normalized))) {
      throw const OnboardingException(
          'La demande doit etre approuvee et valide.');
    }
    final now = DateTime.now();
    if (_lastSend != null &&
        now.difference(_lastSend!) < const Duration(seconds: 60)) {
      throw const OnboardingException(
          'Patientez 60 secondes entre deux demandes de code.');
    }
    forgetSession();
    _lastSend = now;
    await _call('POST', '/auth/v1/otp',
        body: {'email': normalized, 'create_user': false}, emptyOk: true);
  }

  Future<String> _verifiedUser(
      String token, VerifiedPatientIdentity proof, String email) async {
    final data = await _call('GET', '/auth/v1/user', token: token);
    final id = data['id'];
    final metadata = data['app_metadata'];
    final actualEmail = data['email'];
    final confirmed = data['email_confirmed_at'];
    if (id is! String ||
        !RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
                caseSensitive: false)
            .hasMatch(id) ||
        actualEmail is! String ||
        actualEmail.trim().toLowerCase() != email ||
        confirmed is! String ||
        confirmed.isEmpty ||
        metadata is! Map ||
        metadata['cardiocare_patient_request'] != proof.requestId) {
      forgetSession();
      throw const OnboardingException('Identite du compte non confirmee.');
    }
    return id;
  }

  Future<String> verifyOtp(
      VerifiedPatientIdentity proof, String email, String code) async {
    final normalized = normalizeEmail(email);
    if (!RegExp(r'^\d{6,10}$').hasMatch(code.trim())) {
      throw const OnboardingException(
          'Saisissez le code numerique recu par e-mail.');
    }
    forgetSession();
    if (!_allowed.contains(await progress(proof, normalized))) {
      throw const OnboardingException(
          'La demande doit etre approuvee et valide.');
    }
    final response = await _call('POST', '/auth/v1/verify',
        body: {'email': normalized, 'token': code.trim(), 'type': 'email'});
    final token = response['access_token'];
    if (token is! String || token.isEmpty) {
      throw const OnboardingException('Session e-mail non confirmee.');
    }
    // Ignore refresh_token. The isolated session is never persisted.
    final id = await _verifiedUser(token, proof, normalized);
    final status = await progress(proof, normalized);
    if (status != 'password_required' && status != 'ready') {
      throw const OnboardingException(
          'Confirmation e-mail ou approbation non confirmee.');
    }
    _guard();
    _token = token;
    _requestId = proof.requestId;
    _email = normalized;
    _userId = id;
    return status;
  }

  Future<String> _authorizedToken(VerifiedPatientIdentity proof, String email,
      String expectedStatus) async {
    final normalized = normalizeEmail(email);
    final token = _token;
    if (token == null ||
        _requestId != proof.requestId ||
        _email != normalized) {
      throw const OnboardingException(
          'Confirmez votre e-mail avec un nouveau code.');
    }
    if (await progress(proof, normalized) != expectedStatus) {
      throw const OnboardingException(
          'Etat de la demande modifie. Actualisez.');
    }
    final id = await _verifiedUser(token, proof, normalized);
    if (_token != token || id != _userId) {
      forgetSession();
      throw const OnboardingException('Session non valide.');
    }
    return token;
  }

  Future<void> setPassword(
      VerifiedPatientIdentity proof, String email, String password) async {
    final error = passwordError(password);
    if (error != null) throw OnboardingException(error);
    final token = await _authorizedToken(proof, email, 'password_required');
    await _call('PUT', '/auth/v1/user',
        token: token, body: {'password': password});
    if (await progress(proof, email) != 'ready') {
      throw const OnboardingException(
          'Mot de passe non confirme par le serveur. Actualisez.');
    }
  }

  Future<void> activate(VerifiedPatientIdentity proof, String email) async {
    final token = await _authorizedToken(proof, email, 'ready');
    final data = await _call('POST', '/functions/v1/activate-patient',
        token: token, body: {'activation_token': proof.activationToken});
    if (data['status'] != 'activated') {
      throw const OnboardingException('Activation non confirmee.');
    }
    // Revoke the isolated session where supported; never log out other sessions.
    try {
      await _call('POST', '/auth/v1/logout?scope=local',
          token: token, emptyOk: true);
    } catch (_) {
      // The activation was confirmed; no refresh/access token is retained.
    } finally {
      forgetSession();
    }
  }
}
