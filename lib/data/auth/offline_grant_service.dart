import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';
import 'offline_grant.dart';
import 'offline_grant_store.dart';

typedef GrantRequest = Future<String?> Function(String accessToken);

class OfflineGrantService {
  OfflineGrantService({
    required RSAPublicKey trustedKey,
    required String issuer,
    required Map<Role, Duration> maxLifetimeByRole,
    required GrantRequest requestGrant,
    OfflineGrantStore? store,
  })  : _trustedKey = trustedKey,
        _issuer = issuer,
        _limits = Map.unmodifiable(maxLifetimeByRole),
        _requestGrant = requestGrant,
        _store = store ?? OfflineGrantStore();

  factory OfflineGrantService.supabase({
    required SupabaseClient client,
    required RSAPublicKey trustedKey,
    required String issuer,
    required Map<Role, Duration> maxLifetimeByRole,
  }) {
    return OfflineGrantService(
      trustedKey: trustedKey,
      issuer: issuer,
      maxLifetimeByRole: maxLifetimeByRole,
      requestGrant: (accessToken) async {
        if (client.auth.currentSession?.accessToken != accessToken) {
          return null;
        }

        final response = await client.functions.invoke(
          'issue-offline-grant',
          headers: {
            'Authorization': 'Bearer $accessToken',
          },
        );

        if (client.auth.currentSession?.accessToken != accessToken) {
          return null;
        }

        final data = response.data;

        if (response.status != 200 ||
            data is! Map ||
            data['grant'] is! String) {
          return null;
        }

        return data['grant'] as String;
      },
    );
  }

  final RSAPublicKey _trustedKey;
  final String _issuer;
  final Map<Role, Duration> _limits;
  final GrantRequest _requestGrant;
  final OfflineGrantStore _store;

  Future<bool> refresh({
    required String accessToken,
    required String userId,
    required Role role,
    required int permissionsVersion,
    required bool Function() stillAuthorized,
  }) async {
    if (accessToken.isEmpty ||
        userId.isEmpty ||
        permissionsVersion < 1 ||
        !stillAuthorized()) {
      return false;
    }

    final revision = _store.revision;

    final token = await _requestGrant(accessToken);

    if (token == null || !stillAuthorized() || revision != _store.revision) {
      return false;
    }

    final saved = await _store.save(
      token,
      trustedKey: _trustedKey,
      expectedUserId: userId,
      expectedRole: role,
      expectedVersion: permissionsVersion,
      issuer: _issuer,
      maxLifetimeByRole: _limits,
      expectedRevision: revision,
    );

    return saved && stillAuthorized() && revision == _store.revision;
  }

  Future<OfflineGrant?> restore({
    required String userId,
  }) {
    return _store.restore(
      trustedKey: _trustedKey,
      expectedUserId: userId,
      issuer: _issuer,
      maxLifetimeByRole: _limits,
    );
  }

  Future<void> clear() => _store.clear();
}
