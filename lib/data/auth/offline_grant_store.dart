import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models.dart';
import 'offline_grant.dart';

class OfflineGrantStore {
  OfflineGrantStore({
    FlutterSecureStorage? storage,
    DateTime Function()? clock,
  })  : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: false),
            ),
        _clock = clock ?? DateTime.now;

  final FlutterSecureStorage _storage;
  final DateTime Function() _clock;

  static const _key = 'cardiocare_offline_grant_v1';

  static const _lastSeenKey = 'cardiocare_offline_grant_last_seen_v1';

  static Future<void> _tail = Future<void>.value();
  static int _revision = 0;
  static bool _blocked = false;

  int get revision => _revision;

  static Future<T> _serial<T>(
    Future<T> Function() action,
  ) {
    final result = _tail.then<T>((_) => action());

    _tail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return result;
  }

  Future<bool> save(
    String token, {
    required RSAPublicKey trustedKey,
    required String expectedUserId,
    required Role expectedRole,
    required int expectedVersion,
    required String issuer,
    required Map<Role, Duration> maxLifetimeByRole,
    int? expectedRevision,
  }) {
    final generation = expectedRevision ?? _revision;

    return _serial(() async {
      if (_blocked || generation != _revision) {
        return false;
      }

      final grant = OfflineGrant.verify(
        token,
        trustedKey: trustedKey,
        expectedUserId: expectedUserId,
        issuer: issuer,
        maxLifetimeByRole: maxLifetimeByRole,
      );

      if (grant == null ||
          grant.role != expectedRole ||
          grant.permissionsVersion != expectedVersion) {
        return false;
      }

      await _storage.write(
        key: _lastSeenKey,
        value: _clock().millisecondsSinceEpoch.toString(),
      );

      if (_blocked || generation != _revision) {
        return false;
      }

      await _storage.write(
        key: _key,
        value: token,
      );

      return !_blocked && generation == _revision;
    });
  }

  Future<OfflineGrant?> restore({
    required RSAPublicKey trustedKey,
    required String expectedUserId,
    required String issuer,
    required Map<Role, Duration> maxLifetimeByRole,
  }) {
    final generation = _revision;

    return _serial(() async {
      if (_blocked || generation != _revision) {
        return null;
      }

      final token = await _storage.read(key: _key);

      final checkpoint = await _storage.read(
        key: _lastSeenKey,
      );

      if (token == null ||
          checkpoint == null ||
          _blocked ||
          generation != _revision) {
        return null;
      }

      final lastSeen = int.tryParse(checkpoint);
      final now = _clock().millisecondsSinceEpoch;

      // Refus si le temps local a recule.
      if (lastSeen == null || lastSeen <= 0 || now < lastSeen) {
        return null;
      }

      final grant = OfflineGrant.verify(
        token,
        trustedKey: trustedKey,
        expectedUserId: expectedUserId,
        issuer: issuer,
        maxLifetimeByRole: maxLifetimeByRole,
      );

      if (grant == null) {
        return null;
      }

      await _storage.write(
        key: _lastSeenKey,
        value: now.toString(),
      );

      if (_blocked || generation != _revision || grant.isExpired) {
        return null;
      }

      return grant;
    });
  }

  Future<void> clear() {
    final generation = ++_revision;
    _blocked = true;

    return _serial(() async {
      await _storage.delete(key: _key);
      await _storage.delete(key: _lastSeenKey);

      if (generation == _revision) {
        _blocked = false;
      }
    });
  }
}
