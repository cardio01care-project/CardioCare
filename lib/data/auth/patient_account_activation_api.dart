import 'password_rules.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'patient_onboarding_api.dart';

class PatientAccountActivationApi {
  PatientAccountActivationApi({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;
  String? _token;
  bool _pending = false;
  bool _passwordSet = false;

  static bool validPassword(String value) => passwordError(value) == null;

  Future<Object?> _request(String method, String path, Map<String, Object> body) async {
    final base = associatedPatientBackendUri(associatedPatientBackendUrl);
    if (!associatedPatientCloudEnabled || base == null) {
      throw const OnboardingException('Activation patient indisponible.');
    }
    final request = http.Request(method, base.resolve(path))
      ..followRedirects = false
      ..headers.addAll({
        'apikey': associatedPatientPublishableKey,
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      })
      ..body = jsonEncode(body);
    try {
      final response = await _client.send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
      final data = response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) return data;
      final code = data is Map ? data['error_code'] : null;
      throw OnboardingException(switch (code) {
        'otp_expired' => 'Code expiré ou invalide. Demandez un nouveau code à votre assistant médical.',
        'weak_password' => 'Choisissez un mot de passe plus robuste.',
        _ when response.statusCode == 429 => 'Trop de tentatives. Réessayez plus tard.',
        _ when path == '/auth/v1/verify' && response.statusCode < 500 => 'Le code est invalide.',
        _ => 'Activation indisponible. Réessayez plus tard.',
      });
    } on TimeoutException {
      throw const OnboardingException('Délai dépassé. Vérifiez votre connexion.');
    } on http.ClientException {
      throw const OnboardingException('Connexion indisponible. Réessayez.');
    } on FormatException {
      throw const OnboardingException('Réponse du serveur invalide.');
    }
  }

  Future<void> verify(String email, String otp) async {
    _pending = false;
    _passwordSet = false;
    final data = await _request('POST', '/auth/v1/verify', {
      'email': email.trim().toLowerCase(),
      'token': otp.trim(),
      'type': 'email',
    });
    final token = data is Map ? data['access_token'] : null;
    if (token is! String || token.isEmpty) {
      throw const OnboardingException('La session de vérification n’a pas été confirmée.');
    }
    _token = token;
    if (await _request('POST', '/rest/v1/rpc/cardio_patient_account_activation_pending', {}) != true) {
      throw const OnboardingException('Ce compte ne peut pas être activé par ce parcours.');
    }
    _pending = true;
  }

  Future<void> activate(String password) async {
    if (!_pending || _token == null || !validPassword(password)) {
      throw const OnboardingException('Vérifiez le code et choisissez un mot de passe valide.');
    }
    if (!_passwordSet) {
      await _request('PUT', '/auth/v1/user', {'password': password});
      _passwordSet = true;
    }
    if (await _request('POST', '/rest/v1/rpc/cardio_activate_patient', {}) != true) {
      throw const OnboardingException('Activation non confirmée.');
    }
  }

  Future<void> close() async {
    try {
      if (_token != null) await _request('POST', '/auth/v1/logout?scope=local', {});
    } catch (_) {
      // The temporary session is isolated from the app's Supabase client.
    } finally {
      _token = null;
      _client.close();
    }
  }
}
