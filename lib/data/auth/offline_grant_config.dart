import 'dart:convert';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';
import '../models.dart';
import 'offline_grant_service.dart';

OfflineGrantService? createOfflineGrantService(
  SupabaseClient? client, {
  String? publicKeyBase64,
  String? issuer,
}) {
  publicKeyBase64 ??= AppConfig.current.offlinePublicKey;
  issuer ??= AppConfig.current.offlineIssuer;
  if (publicKeyBase64.isEmpty && issuer.isEmpty) {
    return null;
  }

  if (publicKeyBase64.isEmpty || issuer.trim().isEmpty) {
    throw StateError(
      'Configuration Offline RSA incomplete.',
    );
  }

  final pem = utf8
      .decode(
        base64Decode(publicKeyBase64),
      )
      .trim();

  if (!pem.startsWith('-----BEGIN PUBLIC KEY-----') ||
      !pem.endsWith('-----END PUBLIC KEY-----') ||
      pem.contains('PRIVATE KEY')) {
    throw const FormatException(
      'Une cle publique RSA SPKI est obligatoire.',
    );
  }

  final trustedKey = RSAPublicKey(pem);

  if (client == null) {
    return null;
  }

  return OfflineGrantService.supabase(
    client: client,
    trustedKey: trustedKey,
    issuer: issuer,
    maxLifetimeByRole: const {
      Role.patient: Duration(days: 7),
      Role.doctor: Duration(hours: 24),
      Role.secretary: Duration(hours: 24),
    },
  );
}
