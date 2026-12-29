import '../medical_pull_revision.dart';
import '../medical_pull_store.dart';
import 'package:floor_community/floor.dart';

import '../local_db.dart';
import '../local_store.dart';
import 'app_database.dart';
import 'entities.dart';
import 'mappers.dart';

/// [LocalDb] implémenté avec Floor (SQLite). Remplace l'ancien accès sqflite
/// brut : même fichier de base (`cardiocare_local.db`), mêmes tables, mêmes
/// colonnes pour les données du patient.
class FloorLocalStore implements LocalDb, MedicalPullStore {
  @override
  Future<bool> mergePulled(
    LocalTable table,
    Map<String, Object?> row, {
    required String patientId,
    int? serverRevision,
  }) async {
    final clean = MedicalPullRow.validate(table, row, patientId);

    return MedicalPullRevision.merge(
      _db.database,
      table,
      clean,
      serverRevision,
    );
  }

  FloorLocalStore._(this._db);

  final AppDatabase _db;

  /// Migration 1 → 2 : ajoute l'espace secrétaire, la file d'opérations et le
  /// cache. Les tables de la version 1 ne sont pas touchées (aucune perte de
  /// mesures `pending`). Le SQL reproduit ce que Floor génère pour les entités.
  static final Migration migration1to2 = Migration(1, 2, (database) async {
    for (final sql in _v2Tables) {
      await database.execute(sql);
    }
  });

  static const _v2Tables = <String>[
    'CREATE TABLE IF NOT EXISTS `sec_patients` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `name` TEXT NOT NULL, `contact` TEXT NOT NULL, `doctor` TEXT NOT NULL, `state` TEXT NOT NULL, `age` INTEGER, `sex` TEXT, `conditions` TEXT NOT NULL, `code` TEXT, `code_expires_at` INTEGER, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))',
    'CREATE TABLE IF NOT EXISTS `sec_requests` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `patient_name` TEXT NOT NULL, `doctor` TEXT NOT NULL, `requested_at` INTEGER NOT NULL, `state` TEXT NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))',
    'CREATE TABLE IF NOT EXISTS `sec_alerts` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `patient_name` TEXT NOT NULL, `title` TEXT NOT NULL, `critical` INTEGER NOT NULL, `occurred_at` INTEGER NOT NULL, `follow_up` TEXT NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))',
    'CREATE TABLE IF NOT EXISTS `sync_queue` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `kind` TEXT NOT NULL, `payload` TEXT NOT NULL, `attempts` INTEGER NOT NULL, `last_error` TEXT, `next_retry_at` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, PRIMARY KEY (`id`))',
    'CREATE TABLE IF NOT EXISTS `cache_entries` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `content` TEXT NOT NULL, `cached_at` INTEGER NOT NULL, PRIMARY KEY (`id`))',
  ];

  /// Index des recherches fréquentes. Créés à chaque ouverture (IF NOT EXISTS) :
  /// ceux de l'ancienne base sqflite portent les mêmes noms et sont conservés.
  static const _indexes = <String>[
    'CREATE INDEX IF NOT EXISTS idx_measurements_patient_time ON measurements (patient_id, measured_at)',
    'CREATE INDEX IF NOT EXISTS idx_measurements_sync ON measurements (sync_status)',
    'CREATE INDEX IF NOT EXISTS idx_alerts_patient_time ON alerts (patient_id, occurred_at)',
    'CREATE INDEX IF NOT EXISTS idx_alerts_sync ON alerts (sync_status)',
    'CREATE INDEX IF NOT EXISTS idx_symptoms_patient_time ON symptoms (patient_id, noted_at)',
    'CREATE INDEX IF NOT EXISTS idx_symptoms_sync ON symptoms (sync_status)',
    'CREATE INDEX IF NOT EXISTS idx_sec_patients_user ON sec_patients (user_id)',
    'CREATE INDEX IF NOT EXISTS idx_sec_requests_user ON sec_requests (user_id)',
    'CREATE INDEX IF NOT EXISTS idx_sec_alerts_user ON sec_alerts (user_id)',
    'CREATE INDEX IF NOT EXISTS idx_sync_queue_user_retry ON sync_queue (user_id, next_retry_at)',
  ];

  /// Ouvre (ou crée / migre) la base. Lance une exception si SQLite n'est pas
  /// disponible.
  static Future<FloorLocalStore> open(
      {String fileName = 'cardiocare_local.db'}) async {
    final db = await $FloorAppDatabase.databaseBuilder(fileName).addMigrations(
        [migration1to2]).addCallback(Callback(onOpen: (database) async {
      for (final sql in _indexes) {
        await database.execute(sql);
      }
    })).build();
    return FloorLocalStore._(db);
  }

  static int _ms(DateTime d) => d.millisecondsSinceEpoch;

  // ------------------------------------------------------- données du patient

  @override
  Future<void> put(LocalTable table, Map<String, Object?> row) {
    switch (table) {
      case LocalTable.measurements:
        return _db.measurementDao.put(measurementEntityFromMap(row));
      case LocalTable.alerts:
        return _db.alertDao.put(alertEntityFromMap(row));
      case LocalTable.symptoms:
        return _db.symptomDao.put(symptomEntityFromMap(row));
    }
  }

  @override
  Future<List<Map<String, Object?>>> between(
    LocalTable table, {
    required String patientId,
    required DateTime from,
    required DateTime to,
  }) async {
    switch (table) {
      case LocalTable.measurements:
        final r =
            await _db.measurementDao.between(patientId, _ms(from), _ms(to));
        return [for (final e in r) e.toMap()];
      case LocalTable.alerts:
        final r = await _db.alertDao.between(patientId, _ms(from), _ms(to));
        return [for (final e in r) e.toMap()];
      case LocalTable.symptoms:
        final r = await _db.symptomDao.between(patientId, _ms(from), _ms(to));
        return [for (final e in r) e.toMap()];
    }
  }

  @override
  Future<List<Map<String, Object?>>> unsynced(LocalTable table,
      {int limit = 200, String? patientId}) async {
    // Filtrer avant LIMIT pour ne jamais masquer les lignes suivantes.
    return _db.database.query(
      table.sqlName,
      where: 'sync_status NOT IN (?, ?)${patientId == null ? '' : ' AND patient_id = ?'}',
      whereArgs: [SyncStatus.synced.name, SyncStatus.quarantined.name,
        if (patientId != null) patientId],
      orderBy: table == LocalTable.alerts
          ? "CASE WHEN type = 'sos' THEN 0 ELSE 1 END, created_at ASC"
          : 'created_at ASC',
      limit: limit,
    );
  }

  @override
  Future<void> markStatus(
      LocalTable table, Iterable<String> ids, SyncStatus status) async {
    final list = ids.toList();
    final s = status.name;
    // SQLite limite le nombre de paramètres : on traite par paquets.
    for (var i = 0; i < list.length; i += 400) {
      final end = i + 400 > list.length ? list.length : i + 400;
      final chunk = list.sublist(i, end);
      switch (table) {
        case LocalTable.measurements:
          await _db.measurementDao.setStatus(s, chunk);
        case LocalTable.alerts:
          await _db.alertDao.setStatus(s, chunk);
        case LocalTable.symptoms:
          await _db.symptomDao.setStatus(s, chunk);
      }
    }
  }

  @override
  Future<void> markSynced(LocalTable table, Iterable<String> ids) =>
      markStatus(table, ids, SyncStatus.synced);

  @override
  Future<void> resetSyncing(String patientId) async {
    final from = SyncStatus.syncing.name;
    final to = SyncStatus.pending.name;
    await _db.measurementDao.resetStatus(from, to, patientId);
    await _db.alertDao.resetStatus(from, to, patientId);
    await _db.symptomDao.resetStatus(from, to, patientId);
  }

  @override
  Future<int> purgeSynced(LocalTable table, {required DateTime before}) async {
    final synced = SyncStatus.synced.name;
    final limit = _ms(before);
    switch (table) {
      case LocalTable.measurements:
        final n = await _db.measurementDao.countPurgeable(synced, limit) ?? 0;
        await _db.measurementDao.purgeSynced(synced, limit);
        return n;
      case LocalTable.alerts:
        final n = await _db.alertDao.countPurgeable(synced, limit) ?? 0;
        await _db.alertDao.purgeSynced(synced, limit);
        return n;
      case LocalTable.symptoms:
        final n = await _db.symptomDao.countPurgeable(synced, limit) ?? 0;
        await _db.symptomDao.purgeSynced(synced, limit);
        return n;
    }
  }

  @override
  Future<int> count(LocalTable table, {SyncStatus? status}) async {
    final s = status?.name;
    switch (table) {
      case LocalTable.measurements:
        return (s == null
                ? await _db.measurementDao.countAll()
                : await _db.measurementDao.countByStatus(s)) ??
            0;
      case LocalTable.alerts:
        return (s == null
                ? await _db.alertDao.countAll()
                : await _db.alertDao.countByStatus(s)) ??
            0;
      case LocalTable.symptoms:
        return (s == null
                ? await _db.symptomDao.countAll()
                : await _db.symptomDao.countByStatus(s)) ??
            0;
    }
  }

  // ------------------------------------------------------------- secrétaire

  @override
  Future<List<Map<String, Object?>>> secList(
      SecTable table, String userId) async {
    switch (table) {
      case SecTable.patients:
        final r = await _db.secretaryDao.patients(userId);
        return [for (final e in r) e.toMap()];
      case SecTable.requests:
        final r = await _db.secretaryDao.requests(userId);
        return [for (final e in r) e.toMap()];
      case SecTable.alerts:
        final r = await _db.secretaryDao.alerts(userId);
        return [for (final e in r) e.toMap()];
    }
  }

  @override
  Future<void> secPut(SecTable table, Map<String, Object?> row) {
    switch (table) {
      case SecTable.patients:
        return _db.secretaryDao.putPatient(secPatientEntityFromMap(row));
      case SecTable.requests:
        return _db.secretaryDao.putRequest(secRequestEntityFromMap(row));
      case SecTable.alerts:
        return _db.secretaryDao.putAlert(secAlertEntityFromMap(row));
    }
  }

  // -------------------------------------------------- file d'opérations (sync)

  @override
  Future<void> queuePut(Map<String, Object?> op) =>
      _db.syncOpDao.put(syncOpEntityFromMap(op));

  @override
  Future<List<Map<String, Object?>>> queueDue(String userId,
      {required int nowMs, int limit = 50}) async {
    final r = await _db.syncOpDao.due(userId, nowMs, limit);
    return [for (final e in r) e.toMap()];
  }

  @override
  Future<void> queueDone(String id) => _db.syncOpDao.done(id);

  @override
  Future<void> queueFail(String id,
          {required String error, required int nextRetryMs}) =>
      _db.syncOpDao.fail(id, error, nextRetryMs);

  @override
  Future<int> queueCount(String userId) async =>
      await _db.syncOpDao.count(userId) ?? 0;

  @override
  Future<List<Map<String, Object?>>> queueAllOfKind(
      String userId, String kind) async {
    final r = await _db.syncOpDao.allOfKind(userId, kind);
    return [for (final e in r) e.toMap()];
  }

  // ------------------------------------------------------------------ cache

  @override
  Future<void> cachePut(String userId, String key, String json, int atMs) =>
      _db.cacheDao.put(CacheEntryEntity('$userId|$key', userId, json, atMs));

  @override
  Future<(String, int)?> cacheGet(String userId, String key) async {
    final e = await _db.cacheDao.get('$userId|$key');
    return e == null ? null : (e.content, e.cachedAt);
  }

  @override
  Future<void> close() => _db.close();
}
