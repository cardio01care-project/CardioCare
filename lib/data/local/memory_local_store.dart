import 'local_db.dart';
import 'local_store.dart';

/// Version en mémoire de [LocalDb] : utilisée sur le web (où SQLite n'est
/// pas disponible), dans les tests, et en secours si SQLite ne s'ouvre pas.
/// Les données sont perdues à la fermeture de l'application.
class MemoryLocalStore implements LocalDb {
  final Map<LocalTable, Map<String, Map<String, Object?>>> _data = {
    for (final t in LocalTable.values) t: <String, Map<String, Object?>>{},
  };
  final Map<SecTable, Map<String, Map<String, Object?>>> _sec = {
    for (final t in SecTable.values) t: <String, Map<String, Object?>>{},
  };
  final Map<String, Map<String, Object?>> _queue = {};
  final Map<String, (String, int)> _cache = {};

  // ------------------------------------------------------- données du patient

  @override
  Future<void> put(LocalTable table, Map<String, Object?> row) async {
    _data[table]![row['id'] as String] = Map<String, Object?>.of(row);
  }

  @override
  Future<List<Map<String, Object?>>> between(
    LocalTable table, {
    required String patientId,
    required DateTime from,
    required DateTime to,
  }) async {
    final a = from.millisecondsSinceEpoch;
    final b = to.millisecondsSinceEpoch;
    final c = table.timeColumn;
    final out = <Map<String, Object?>>[
      for (final r in _data[table]!.values)
        if (r['patient_id'] == patientId &&
            (r[c] as int) >= a &&
            (r[c] as int) < b)
          Map<String, Object?>.of(r),
    ];
    out.sort((x, y) => (x[c] as int).compareTo(y[c] as int));
    return out;
  }

  @override
  Future<List<Map<String, Object?>>> unsynced(LocalTable table,
      {int limit = 200, String? patientId}) async {
    final out = <Map<String, Object?>>[
      for (final r in _data[table]!.values)
        if (r['sync_status'] != SyncStatus.synced.name &&
            (patientId == null || r['patient_id'] == patientId))
          Map<String, Object?>.of(r),
    ];
    out.sort(
        (x, y) => (x['created_at'] as int).compareTo(y['created_at'] as int));
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  @override
  Future<void> markStatus(
      LocalTable table, Iterable<String> ids, SyncStatus status) async {
    for (final id in ids) {
      final row = _data[table]![id];
      if (row != null) row['sync_status'] = status.name;
    }
  }

  @override
  Future<void> markSynced(LocalTable table, Iterable<String> ids) =>
      markStatus(table, ids, SyncStatus.synced);

  @override
  Future<void> resetSyncing(String patientId) async {
    for (final rows in _data.values) {
      for (final r in rows.values) {
        if (r['patient_id'] == patientId &&
            r['sync_status'] == SyncStatus.syncing.name) {
          r['sync_status'] = SyncStatus.pending.name;
        }
      }
    }
  }

  @override
  Future<int> purgeSynced(LocalTable table, {required DateTime before}) async {
    final limit = before.millisecondsSinceEpoch;
    final rows = _data[table]!;
    final old = <String>[
      for (final e in rows.entries)
        if (e.value['sync_status'] == SyncStatus.synced.name &&
            (e.value[table.timeColumn] as int) < limit)
          e.key,
    ];
    for (final id in old) {
      rows.remove(id);
    }
    return old.length;
  }

  @override
  Future<int> count(LocalTable table, {SyncStatus? status}) async {
    final rows = _data[table]!.values;
    if (status == null) return rows.length;
    return rows.where((r) => r['sync_status'] == status.name).length;
  }

  // ------------------------------------------------------------- secrétaire

  @override
  Future<List<Map<String, Object?>>> secList(
      SecTable table, String userId) async {
    final out = <Map<String, Object?>>[
      for (final r in _sec[table]!.values)
        if (r['user_id'] == userId) Map<String, Object?>.of(r),
    ];
    out.sort(
        (x, y) => (x['created_at'] as int).compareTo(y['created_at'] as int));
    return out;
  }

  @override
  Future<void> secPut(SecTable table, Map<String, Object?> row) async {
    _sec[table]![row['id'] as String] = Map<String, Object?>.of(row);
  }

  // -------------------------------------------------- file d'opérations (sync)

  @override
  Future<void> queuePut(Map<String, Object?> op) async {
    _queue[op['id'] as String] = Map<String, Object?>.of(op);
  }

  @override
  Future<List<Map<String, Object?>>> queueDue(String userId,
      {required int nowMs, int limit = 50}) async {
    final out = <Map<String, Object?>>[
      for (final r in _queue.values)
        if (r['user_id'] == userId && (r['next_retry_at'] as int) <= nowMs)
          Map<String, Object?>.of(r),
    ];
    out.sort(
        (x, y) => (x['created_at'] as int).compareTo(y['created_at'] as int));
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  @override
  Future<void> queueDone(String id) async {
    _queue.remove(id);
  }

  @override
  Future<void> queueFail(String id,
      {required String error, required int nextRetryMs}) async {
    final r = _queue[id];
    if (r == null) return;
    r['attempts'] = ((r['attempts'] as int?) ?? 0) + 1;
    r['last_error'] = error;
    r['next_retry_at'] = nextRetryMs;
  }

  @override
  Future<int> queueCount(String userId) async =>
      _queue.values.where((r) => r['user_id'] == userId).length;

  @override
  Future<List<Map<String, Object?>>> queueAllOfKind(
      String userId, String kind) async {
    final out = <Map<String, Object?>>[
      for (final r in _queue.values)
        if (r['user_id'] == userId && r['kind'] == kind)
          Map<String, Object?>.of(r),
    ];
    out.sort((a, b) =>
        (a['created_at'] as int).compareTo(b['created_at'] as int));
    return out;
  }

  // ------------------------------------------------------------------ cache

  @override
  Future<void> cachePut(String userId, String key, String json, int atMs) async {
    _cache['$userId|$key'] = (json, atMs);
  }

  @override
  Future<(String, int)?> cacheGet(String userId, String key) async =>
      _cache['$userId|$key'];

  @override
  Future<void> close() async {}
}
