import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';

/// Online authorization for one authenticated session. Never deserialize this
/// decision from SQLite or Auth storage. An offline issuer must sign the
/// subject, role, permissions version, issuer, audience and bounded expiry;
/// offline restoration also requires trusted key provisioning.
class AccountAccess {
  const AccountAccess._(this.id, this.role, this.version);

  final String id;
  final Role role;
  final int version;

  /// A proof can only confirm this previously verified grant. Its signer,
  /// lifetime policy must come from trusted application configuration.
  /// Offline restoration stays disabled until those are provisioned.
  bool acceptsOfflineProof(String proof,
      {required RSAPublicKey trustedKey,
      required String issuer,
      required Duration maxLifetime}) {
    try {
      if (proof.length > 16384 ||
          issuer.isEmpty ||
          JWT.decode(proof).header?['alg'] != 'RS256') return false;
      final claims =
          JWT.verify(proof, trustedKey, issuer: issuer, subject: id).payload;
      if (claims is! Map ||
          claims['aud'] != 'cardiocare-offline' ||
          claims['role'] != role.name ||
          claims['permissions_version'] is! int ||
          claims['permissions_version'] != version ||
          claims['is_active'] != true) return false;
      final issued = claims['iat'], expires = claims['exp'];
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      return issued is int &&
          expires is int &&
          issued <= now &&
          now < expires &&
          expires - issued <= maxLifetime.inSeconds;
    } catch (_) {
      return false;
    }
  }

  static Future<AccountAccess?> verify(
      SupabaseClient client, Session session) async {
    final identity = await _verifiedIdentity(client, session);
    return identity == null ? null : await _readActiveRole(client, identity.id);
  }

  static Future<({AccountAccess? access, bool? emailVerified})> verifyForLogin(
      SupabaseClient client, Session session) async {
    final identity = await _verifiedIdentity(client, session);
    if (identity == null) return (access: null, emailVerified: null);
    if (identity.emailConfirmedAt == null) {
      return (access: null, emailVerified: false);
    }
    return (
      access: await _readActiveRole(client, identity.id),
      emailVerified: true,
    );
  }

  static Future<User?> _verifiedIdentity(
      SupabaseClient client, Session session) async {
    final identity = (await client.auth.getUser(session.accessToken)).user;
    return identity?.id == session.user.id ? identity : null;
  }

  static Future<AccountAccess?> _readActiveRole(
      SupabaseClient client, String userId) async {
    final row = await client
        .from('account_roles')
        .select('user_id,role,is_active,permissions_version')
        .eq('user_id', userId)
        .maybeSingle();
    if (row == null ||
        row['user_id'] != userId ||
        row['is_active'] != true) return null;
    final role = Role.values.where((r) => r.name == row['role']).firstOrNull;
    final version = row['permissions_version'];
    if (role == null || version is! int || version < 1) return null;
    return AccountAccess._(userId, role, version);
  }
}
