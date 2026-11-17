import 'local_store.dart';

/// Version en mémoire de [LocalStore] : utilisée sur le web (où SQLite n'est
/// pas disponible), dans les tests, et en secours si SQLite ne s'ouvre pas.
/// Les données sont perdues à la fermeture de l'application.
class MemoryLocalStore implements LocalStore {
  final Map<LocalTable, Map<String, Map<String, Object?>>> _data = {
    for (final t in LocalTable.values) t: <String, Map<String, Object?>>{},
  };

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
      {int limit = 200}) async {
    final out = <Map<String, Object?>>[
      for (final r in _data[table]!.values)
        if (r['sync_status'] != SyncStatus.synced.name)
          Map<String, Object?>.of(r),
    ];
    out.sort(
        (x, y) => (x['created_at'] as int).compareTo(y['created_at'] as int));
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  @override
  Future<void> markSynced(LocalTable table, Iterable<String> ids) async {
    for (final id in ids) {
      final row = _data[table]![id];
      if (row != null) row['sync_status'] = SyncStatus.synced.name;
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

  @override
  Future<void> close() async {}
}
