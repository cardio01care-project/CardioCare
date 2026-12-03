import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import '../local/local_db.dart';
import '../local/local_store.dart';

/// Le serveur n'a pas (encore) les tables ou l'endpoint nécessaires. Ce n'est
/// pas un échec des données : elles restent `pending` et on réessaie plus tard.
class SyncUnavailable implements Exception {
  const SyncUnavailable(this.reason);
  final String reason;
  @override
  String toString() => 'SyncUnavailable: $reason';
}

/// Envoi vers le serveur. Une implémentation ne doit retourner que les `id`
/// que le serveur a CONFIRMÉS ; en cas d'échec elle lève une exception.
abstract class RemoteSync {
  Future<Set<String>> upsert(LocalTable table, List<Map<String, Object?>> rows);
}

/// Traite une opération de la file (`sync_queue`). Doit lever une exception
/// si le serveur n'a pas confirmé.
typedef OpHandler = Future<void> Function(Map<String, Object?> payload);

class SyncReport {
  const SyncReport({this.sent = 0, this.failed = 0, this.skipped = false});
  final int sent, failed;
  final bool skipped;
}

/// Synchronisation SQLite → serveur (offline-first).
///
/// - envoie par paquets les lignes `pending` / `failed` du compte connecté
///   (jamais celles d'un autre compte du téléphone) ;
/// - une ligne n'est `synced` qu'après confirmation du serveur ; sinon elle est
///   `failed` et réessayée (attente croissante) ; elle n'est JAMAIS supprimée ;
/// - idempotent : l'`id` (UUID créé sur le téléphone) sert de clé côté serveur,
///   un nouvel essai ne crée donc pas de doublon ;
/// - interruption de l'appli : au démarrage, `syncing` repasse à `pending`.
class SyncService {
  SyncService({
    required this.db,
    required this.remote,
    required this.userId,
    this.onAvailabilityChanged,
    this.handlers = const {},
    this.interval = const Duration(seconds: 30),
    this.batchSize = 200,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LocalDb db;
  final RemoteSync remote;
  final String userId;

  /// Appelé quand le serveur devient joignable (true) ou indisponible (false).
  final void Function(bool available)? onAvailabilityChanged;

  /// Gestionnaires des opérations de la file, par `kind`. Sans gestionnaire,
  /// l'opération reste en file (en attendant l'endpoint du serveur).
  final Map<String, OpHandler> handlers;

  final Duration interval;
  final int batchSize;
  final DateTime Function() _clock;

  Timer? _timer;
  bool _running = false;
  bool _disposed = false;
  bool? _available;
  int _failures = 0;
  DateTime _notBefore = DateTime.fromMillisecondsSinceEpoch(0);

  bool? get available => _available;

  /// Démarre : reprise après interruption, première synchro, puis périodique.
  void start() {
    unawaited(_boot());
    _timer = Timer.periodic(interval, (_) => unawaited(syncNow()));
  }

  Future<void> _boot() async {
    try {
      await db.resetSyncing(userId);
    } catch (_) {}
    await syncNow();
  }

  /// À appeler après une écriture locale : synchronise sans attendre.
  void trigger() {
    if (!_disposed) unawaited(syncNow());
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }

  /// Date de la dernière synchronisation réussie (null si jamais).
  Future<DateTime?> lastSync() async {
    final c = await db.cacheGet(userId, lastSyncKey);
    return c == null ? null : DateTime.fromMillisecondsSinceEpoch(c.$2);
  }

  static const lastSyncKey = 'sync:last';

  /// Attente croissante : 10 s, 20 s, 40 s … plafonnée à 5 minutes.
  static Duration backoff(int failures) {
    final n = failures < 0 ? 0 : (failures > 6 ? 6 : failures);
    final secs = 5 * (1 << n);
    return Duration(seconds: secs > 300 ? 300 : secs);
  }

  /// Une passe de synchronisation. [force] ignore l'attente après un échec.
  Future<SyncReport> syncNow({bool force = false}) async {
    if (_running || _disposed) return const SyncReport(skipped: true);
    if (!force && _clock().isBefore(_notBefore)) {
      return const SyncReport(skipped: true);
    }
    _running = true;
    var sent = 0, failed = 0;
    try {
      for (final table in LocalTable.values) {
        for (var guard = 0; guard < 50; guard++) {
          final rows = await db.unsynced(table,
              limit: batchSize, patientId: userId);
          if (rows.isEmpty) break;
          final ids = [for (final r in rows) r['id'] as String];
          await db.markStatus(table, ids, SyncStatus.syncing);
          Set<String> confirmed;
          try {
            confirmed = await remote.upsert(table, rows);
          } on SyncUnavailable catch (e) {
            await db.markStatus(table, ids, SyncStatus.pending);
            _setAvailable(false);
            _notBefore = _clock().add(const Duration(minutes: 10));
            debugPrint('Sync indisponible : ${e.reason}');
            return SyncReport(sent: sent, failed: failed);
          } catch (e) {
            await db.markStatus(table, ids, SyncStatus.failed);
            failed += ids.length;
            _failures++;
            _notBefore = _clock().add(backoff(_failures));
            debugPrint('Sync : échec réseau/serveur ($e)');
            return SyncReport(sent: sent, failed: failed);
          }
          final ok = [for (final id in ids) if (confirmed.contains(id)) id];
          final missing = [for (final id in ids) if (!confirmed.contains(id)) id];
          if (ok.isNotEmpty) await db.markSynced(table, ok);
          if (missing.isNotEmpty) {
            // Pas confirmées : on les garde pour un nouvel essai.
            await db.markStatus(table, missing, SyncStatus.failed);
            failed += missing.length;
          }
          sent += ok.length;
          _failures = 0;
          _setAvailable(true);
          if (missing.isNotEmpty || rows.length < batchSize) break;
        }
      }
      final opsFailed = await _processQueue();
      failed += opsFailed;
      if (sent > 0 || _available == true) {
        await db.cachePut(userId, lastSyncKey, '', _clock().millisecondsSinceEpoch);
      }
      return SyncReport(sent: sent, failed: failed);
    } finally {
      _running = false;
    }
  }

  Future<int> _processQueue() async {
    var failed = 0;
    final due = await db.queueDue(userId,
        nowMs: _clock().millisecondsSinceEpoch, limit: 50);
    for (final op in due) {
      final handler = handlers[op['kind']];
      if (handler == null) continue; // endpoint pas encore disponible
      final id = op['id'] as String;
      try {
        final payload = jsonDecode(op['payload'] as String);
        await handler(Map<String, Object?>.from(payload as Map));
        await db.queueDone(id);
      } catch (e) {
        failed++;
        final attempts = ((op['attempts'] as int?) ?? 0) + 1;
        await db.queueFail(id,
            error: e.toString(),
            nextRetryMs:
                _clock().add(backoff(attempts)).millisecondsSinceEpoch);
      }
    }
    return failed;
  }

  void _setAvailable(bool v) {
    if (_available == v) return;
    _available = v;
    onAvailabilityChanged?.call(v);
  }
}
