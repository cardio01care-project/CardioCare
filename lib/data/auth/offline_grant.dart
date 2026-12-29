import 'offline_grant_lifetime.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

import '../models.dart';

/// Autorisation locale signee par le serveur.
class OfflineGrant {
  OfflineGrant._({
    required this.userId,
    required this.role,
    required this.permissionsVersion,
    required this.issuedAt,
    required this.expiresAt,
  }) : _lifetime = OfflineGrantLifetime(expiresAt: expiresAt);

  final OfflineGrantLifetime _lifetime;

  final String userId;
  final Role role;
  final int permissionsVersion;
  final DateTime issuedAt;
  final DateTime expiresAt;

  bool get isExpired => _lifetime.isExpired;

  static OfflineGrant? verify(
    String token, {
    required RSAPublicKey trustedKey,
    required String expectedUserId,
    required String issuer,
    required Map<Role, Duration> maxLifetimeByRole,
  }) {
    try {
      if (token.isEmpty ||
          token.length > 16384 ||
          token.split('.').length != 3 ||
          expectedUserId.isEmpty ||
          issuer.isEmpty) {
        return null;
      }

      if (JWT.decode(token).header?['alg'] != 'RS256') {
        return null;
      }

      final jwt = JWT.verify(
        token,
        trustedKey,
        issuer: issuer,
        subject: expectedUserId,
      );

      final claims = jwt.payload;

      if (claims is! Map ||
          claims['sub'] != expectedUserId ||
          claims['iss'] != issuer ||
          claims['aud'] != 'cardiocare-offline' ||
          claims['is_active'] != true) {
        return null;
      }

      final role =
          Role.values.where((r) => r.name == claims['role']).firstOrNull;

      final version = claims['permissions_version'];
      final issued = claims['iat'];
      final expires = claims['exp'];

      if (role == null ||
          version is! int ||
          version < 1 ||
          issued is! int ||
          expires is! int) {
        return null;
      }

      final configuredLimit = maxLifetimeByRole[role];

      if (configuredLimit == null || configuredLimit.inSeconds <= 0) {
        return null;
      }

      final serverLimit = role == Role.patient ? 604800 : 86400;

      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

      if (issued <= 0 ||
          issued > now ||
          expires <= now ||
          expires <= issued ||
          expires - issued > configuredLimit.inSeconds ||
          expires - issued > serverLimit) {
        return null;
      }

      return OfflineGrant._(
        userId: expectedUserId,
        role: role,
        permissionsVersion: version,
        issuedAt: DateTime.fromMillisecondsSinceEpoch(
          issued * 1000,
          isUtc: true,
        ),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(
          expires * 1000,
          isUtc: true,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
