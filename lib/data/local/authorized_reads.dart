import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException;

import '../api.dart';
import '../models.dart';
import 'local_db.dart';

bool transportFailure(Object e) =>
    e is TimeoutException ||
    e is http.ClientException ||
    (e is AuthRetryableFetchException &&
        (e.statusCode == null || e.statusCode == '0'));

/// A verified session owns one namespace. Serialize refreshes even across
/// provider recreation so an old response cannot overwrite a newer snapshot.
class AuthorizedReads {
  AuthorizedReads(
    this.db,
    this.user,
    this.role,
    this.version, {
    required this.current,
    required this.offline,
    required this.verify,
    required this.restore,
    required String project,
    FlutterSecureStorage vault = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  }) : _vault = vault,
       _scope = jsonEncode(['cc2', project, user, role.name, version]);

  final LocalDb db;
  final String user, _scope;
  final Role role;
  final int version;
  final bool Function() current, offline;
  final Future<bool> Function() verify;
  final Future<bool> Function(Object) restore;
  final FlutterSecureStorage _vault;
  static Future<void> _tail = Future.value();
  static final _blocked = <String>{};
  static final _rng = Random.secure();
  static Uint8List _random(int size) =>
      Uint8List.fromList(List.generate(size, (_) => _rng.nextInt(256)));
  String _hash(String name) => base64Url
      .encode(SHA256Digest().process(utf8.encode(jsonEncode([_scope, name]))));
  String get _key => 'cc2_${_hash("key")}';

  void check([Role? expected]) {
    if (!current() ||
        version < 1 ||
        user.isEmpty ||
        (expected != null && expected != role)) {
      throw const Unavailable();
    }
  }

  Future<T> guarded<T>(Future<T> Function() work) async {
    check();
    final wasOffline = offline();
    final result = await work();
    check();
    if (wasOffline && !offline()) throw const Unavailable();
    return result;
  }

  Future<T> serial<T>(Future<T> Function() work) {
    final job = _tail.then((_) => guarded(work));
    _tail = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  String get _revocation => _hash('revoked');

  Future<void> invalidate() async {
    _blocked.add(_scope);
    try {
      await _vault.write(key: _key, value: base64Encode(_random(32)));
    } catch (_) {
      // The old key may still be readable after a restart. Keep the memory
      // barrier too if neither durable store accepts the invalidation.
      await db.cachePut(user, _revocation, 'blocked',
          DateTime.now().millisecondsSinceEpoch);
      _blocked.remove(_scope);
      rethrow;
    }
    _blocked.remove(_scope);
  }

  Future<Uint8List?> _secret(bool create) async {
    check();
    if (_blocked.contains(_scope)) throw const Unavailable();
    final marker = await guarded(() => db.cacheGet(user, _revocation));
    if (marker != null && marker.$1 != 'active') {
      if (!create || offline()) throw const Unavailable();
      // Only an authorized online replacement can reopen the namespace,
      // and only with a new key, never the one left behind by a failed write.
      final fresh = _random(32);
      await guarded(() => _vault.write(key: _key, value: base64Encode(fresh)));
      await guarded(() => db.cachePut(user, _revocation, 'active',
          DateTime.now().millisecondsSinceEpoch));
      return fresh;
    }
    var raw = await guarded(() => _vault.read(key: _key));
    if (raw == null && create) {
      raw = base64Encode(_random(32));
      await guarded(() => _vault.write(key: _key, value: raw));
    }
    if (raw == null) return null;
    return base64Decode(raw);
  }

  Uint8List _crypt(bool encrypt, Uint8List secret, Uint8List iv, String slot,
      Uint8List input) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(encrypt,
          AEADParameters(KeyParameter(secret), 128, iv, utf8.encode(slot)));
    return cipher.process(input);
  }

  Future<void> _save(String slot, Object value) async {
    final secret = (await _secret(true))!;
    final iv = _random(12);
    final body = _crypt(true, secret, iv, slot, utf8.encode(jsonEncode(value)));
    await guarded(() => db.cachePut(user, _hash(slot + base64Encode(secret)),
        base64Encode([...iv, ...body]), DateTime.now().millisecondsSinceEpoch));
  }

  Future<Object> _load(String slot) async {
    if (!offline()) throw const Unavailable();
    final value = await _decryptSlot(slot);
    if (!offline() || value == null) throw const Unavailable();
    return value;
  }

  Future<Object?> _decryptSlot(String slot) async {
    final secret = await _secret(false);
    if (secret == null) return null;
    final row = await guarded(
        () => db.cacheGet(user, _hash(slot + base64Encode(secret))));
    if (row == null) return null;
    final data = base64Decode(row.$1);
    return jsonDecode(utf8.decode(
            _crypt(false, secret, data.sublist(0, 12), slot, data.sublist(12))))
        as Object;
  }

  // Patient-owned provenance, independent of server snapshots. One bucket per
  // hour avoids a secure-storage round trip for each point in a chart.
  String _bucket(int ms) =>
      'capture:$user:${ms ~/ Duration.millisecondsPerHour}';

  Future<Map<String, dynamic>> _proofs(String slot) async {
    check(Role.patient);
    final data = await guarded(() => _decryptSlot(slot));
    return data == null ? {} : data as Map<String, dynamic>;
  }

  // serial() et non transaction() : noter la provenance d’une mesure locale ne
  // demande pas le réseau, et un échec ne doit pas effacer les preuves.
  Future<void> recordCapture(String id, int ms, int bpm) => serial(() async {
        check(Role.patient);
        final slot = _bucket(ms);
        final proofs = await _proofs(slot);
        proofs[id] = [ms, bpm];
        await _save(slot, proofs);
      });

  Future<Set<String>> confirmedCaptures(List<Map<String, Object?>> rows) =>
      transaction(() => _confirmedCaptures(rows));

  Future<Set<String>> _confirmedCaptures(List<Map<String, Object?>> rows) async {
    check(Role.patient);
    final ids = <String>{};
    String? previous;
    Map<String, dynamic> proofs = {};
    for (final row in rows) {
      if (row['simulated'] != 0) continue;
      final slot = _bucket(row['measured_at'] as int);
      if (slot != previous) {
        proofs = await _proofs(slot);
        previous = slot;
      }
      final proof = proofs[row['id']];
      if (proof is List &&
          proof.length == 2 &&
          proof.first == row['measured_at'] &&
          proof.last == row['bpm']) {
        ids.add(row['id'] as String);
      }
    }
    return ids;
  }

  /// Only transport failures can enter the verified offline state.
  Future<void> authorize() async {
    check();
    if (offline()) return;
    try {
      if (!await guarded(verify)) throw const Unavailable();
    } catch (e) {
      check();
      if (!transportFailure(e) ||
          !await guarded(() => restore(e)) ||
          !offline()) {
        rethrow;
      }
    }
  }

  /// Caller holds serial(). A successful empty list is a complete snapshot.
  Future<Object> read(String slot, Future<Object> Function() fetch) async {
    check();
    if (offline()) return _load(slot);
    late Object value;
    try {
      value = await guarded(fetch);
    } catch (e) {
      check();
      if (!transportFailure(e) ||
          !await guarded(() => restore(e)) ||
          !offline()) {
        rethrow;
      }
      return _load(slot);
    }
    await _save(slot, value);
    return value;
  }

  /// Patch the existing snapshot only after confirmation. Write failures
  /// leave the snapshot intact, unlike a failed read transaction.
  Future<void> editDoctorAlert(
    AlertItem alert,
    Future<Map<String, dynamic>> Function() submit,
  ) =>
      serial(() async {
        check(Role.doctor);
        if (offline()) throw const Unavailable();
        try {
          if (!await guarded(verify) || offline()) throw const Unavailable();
          final slot = 'alerts:${alert.patientId}';
          final value = await _decryptSlot(slot);
          if (value is! List || offline()) throw const Unavailable();
          final rows = value.cast<Map<String, dynamic>>();
          final index = rows.indexWhere((row) =>
              row['id'] == alert.id && row['patient_id'] == alert.patientId);
          if (index < 0 || rows[index]['sync_revision'] != alert.syncRevision) {
            throw const Unavailable();
          }

          final confirmed = await guarded(submit);
          check(Role.doctor);
          if (offline()) throw const Unavailable();
          rows[index] = {
            ...rows[index],
            'status': confirmed['status'],
            'note': confirmed['note'],
            'sync_revision': confirmed['sync_revision'],
          };
          await _save(slot, rows);
        } catch (e) {
          if (transportFailure(e) && current() && !offline()) {
            await guarded(() => restore(e));
          }
          rethrow;
        }
      });

  Future<T> transaction<T>(Future<T> Function() work) => serial(() async {
        try {
          await authorize();
          final result = await guarded(work);
          await authorize();
          return result;
        } catch (e) {
          // Never fall back to an earlier generation after a denial, invalid
          // response or failed replacement. An offline cache miss is harmless.
          // Une coupure réseau n’est pas un refus : garder les données locales.
          if (!transportFailure(e) && (!offline() || e is! Unavailable)) {
            await invalidate();
          }
          rethrow;
        }
      });
}
