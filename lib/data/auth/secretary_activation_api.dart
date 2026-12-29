import 'password_rules.dart';
import 'dart:convert';

import 'package:http/http.dart' as http;

enum SecretaryActivationStatus {
  pendingPassword,
  ready,
  activated,
  unavailable,
}

class SecretaryActivationApi {
  SecretaryActivationApi({
    required String url,
    required String publishableKey,
    http.Client? client,
  })  : _base = Uri.parse(url),
        _key = publishableKey,
        _http = client ?? http.Client() {
    if (_base.scheme != 'https' ||
        _base.host.isEmpty ||
        _base.userInfo.isNotEmpty ||
        _base.hasQuery ||
        _base.hasFragment ||
        _key.isEmpty) {
      throw ArgumentError('Configuration invalide.');
    }
  }

  final Uri _base;
  final String _key;
  final http.Client _http;

  String? _token;

  bool _busy = false;
  bool _closed = false;

  bool get hasVerifiedSession => !_closed && _token != null;

  Future<T> _run<T>(Future<T> Function() action) async {
    if (_closed || _busy) {
      throw StateError('Operation indisponible.');
    }

    _busy = true;

    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  Future<dynamic> _request(
    String path,
    Map<String, dynamic> body, {
    String method = 'POST',
    bool authenticated = false,
  }) async {
    if (_closed) {
      throw StateError('Session fermee.');
    }

    final token = _token;

    if (authenticated && token == null) {
      throw StateError('Verifiez votre email.');
    }

    final request = http.Request(
      method,
      _base.resolve(path),
    );

    request.followRedirects = false;

    request.headers.addAll({
      'apikey': _key,
      'Content-Type': 'application/json',
      if (authenticated) 'Authorization': 'Bearer $token',
    });

    request.body = jsonEncode(body);

    final response = await (() async {
      final stream = await _http.send(request);
      return http.Response.fromStream(stream);
    })()
        .timeout(const Duration(seconds: 20));

    if (_closed) {
      throw StateError('Session fermee.');
    }

    if (response.statusCode == 429) {
      throw Exception('Trop de demandes. Reessayez plus tard.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Operation refusee ou indisponible '
        '(${response.statusCode}).',
      );
    }

    return response.body.isEmpty ? null : jsonDecode(response.body);
  }

  Future<void> requestCode(String email) => _run(() async {
        final address = email.trim().toLowerCase();

        if (_token != null) {
          throw StateError('Session deja ouverte.');
        }

        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address) ||
            address.length > 254) {
          throw ArgumentError('Adresse email invalide.');
        }

        await _request('/auth/v1/otp', {
          'email': address,
          'create_user': false,
        });
      });

  Future<SecretaryActivationStatus> verifyCode(
    String address,
    String code,
  ) =>
      _run(() async {
        final email = address.trim().toLowerCase();

        if (_token != null) {
          throw StateError('Session deja ouverte.');
        }

        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ||
            email.length > 254) {
          throw ArgumentError('Adresse email invalide.');
        }

        if (!RegExp(r'^\d{6,10}$').hasMatch(code.trim())) {
          throw ArgumentError('Code invalide.');
        }

        final data = await _request('/auth/v1/verify', {
          'email': email,
          'token': code.trim(),
          'type': 'email',
        });

        if (data is! Map ||
            data['access_token'] is! String ||
            (data['access_token'] as String).isEmpty) {
          throw StateError('Session non confirmee.');
        }

        _token = data['access_token'] as String;

        return _status();
      });

  Future<SecretaryActivationStatus> _status() async {
    final result = await _request(
      '/rest/v1/rpc/cardio_secretary_activation_status',
      {},
      authenticated: true,
    );

    return switch (result) {
      'pending_password' => SecretaryActivationStatus.pendingPassword,
      'ready' => SecretaryActivationStatus.ready,
      'activated' => SecretaryActivationStatus.activated,
      'unavailable' => SecretaryActivationStatus.unavailable,
      _ => throw StateError('Statut inattendu.'),
    };
  }

  Future<SecretaryActivationStatus> status() => _run(_status);

  Future<void> finish(String password) => _run(() async {
        var current = await _status();

        if (current == SecretaryActivationStatus.activated) {
          return;
        }

        if (current == SecretaryActivationStatus.unavailable) {
          throw Exception('Compte non autorise.');
        }

        if (current == SecretaryActivationStatus.pendingPassword) {
          final error = passwordError(password);
          if (error != null) throw ArgumentError(error);

          await _request(
            '/auth/v1/user',
            {'password': password},
            method: 'PUT',
            authenticated: true,
          );

          current = await _status();
        }

        if (current != SecretaryActivationStatus.ready) {
          throw StateError('Activation non autorisee.');
        }

        await _request(
          '/rest/v1/rpc/cardio_activate_secretary',
          {},
          authenticated: true,
        );

        if (await _status() != SecretaryActivationStatus.activated) {
          throw Exception('Activation non confirmee.');
        }
      });

  Future<void> close() async {
    if (_closed) return;

    final token = _token;

    _closed = true;
    _token = null;

    try {
      if (token != null) {
        await _http.post(
          _base.resolve('/auth/v1/logout?scope=local'),
          headers: {
            'apikey': _key,
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // Le jeton local est deja efface.
    } finally {
      _http.close();
    }
  }
}
