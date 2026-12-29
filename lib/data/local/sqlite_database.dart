import 'medical_pull_revision.dart';
import 'medical_pull_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'local_store.dart';

/// Base SQLite du téléphone : stockage durable des mesures, alertes et
/// symptômes, avec ou sans connexion Internet.
///
/// Toutes les requêtes filtrent par `patient_id` : plusieurs comptes peuvent
/// se connecter sur le même téléphone sans voir les données les uns des autres.
class SqliteLocalStore implements LocalStore, MedicalPullStore {
  @override
  Future<bool> mergePulled(
    LocalTable table,
    Map<String, Object?> row, {
    required String patientId,
    int? serverRevision,
  }) async {
    final clean = MedicalPullRow.validate(table, row, patientId);

    return MedicalPullRevision.merge(
      _db,
      table,
      clean,
      serverRevision,
    );
  }

  SqliteLocalStore._(this._db);

  final Database _db;

  static const _schema = <String>[
    '''
CREATE TABLE measurements (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL,
  bpm INTEGER NOT NULL,
  simulated INTEGER NOT NULL DEFAULT 0,
  measured_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'pending'
)''',
    'CREATE INDEX idx_measurements_patient_time ON measurements (patient_id, measured_at)',
    'CREATE INDEX idx_measurements_sync ON measurements (sync_status)',
    '''
CREATE TABLE alerts (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL,
  patient_name TEXT NOT NULL DEFAULT '',
  type TEXT NOT NULL,
  severity TEXT NOT NULL,
  bpm INTEGER,
  duration_s INTEGER NOT NULL DEFAULT 0,
  rule TEXT,
  low INTEGER,
  high INTEGER,
  status TEXT NOT NULL DEFAULT 'sent',
  note TEXT,
  position TEXT,
  simulated INTEGER NOT NULL DEFAULT 0,
  occurred_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'pending'
)''',
    'CREATE INDEX idx_alerts_patient_time ON alerts (patient_id, occurred_at)',
    'CREATE INDEX idx_alerts_sync ON alerts (sync_status)',
    '''
CREATE TABLE symptoms (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL,
  symptoms TEXT NOT NULL,
  comment TEXT NOT NULL DEFAULT '',
  alert_id TEXT,
  noted_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'pending'
)''',
    'CREATE INDEX idx_symptoms_patient_time ON symptoms (patient_id, noted_at)',
    'CREATE INDEX idx_symptoms_sync ON symptoms (sync_status)',
  ];

  /// Ouvre (ou crée) la base. Lance une exception si SQLite n'est pas
  /// disponible sur la plateforme (voir `openLocalStore`).
  static Future<SqliteLocalStore> open(
      {String fileName = 'cardiocare_local.db'}) async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, fileName),
      version: 1,
      onCreate: (db, version) async {
        for (final sql in _schema) {
          await db.execute(sql);
        }
      },
    );
    return SqliteLocalStore._(db);
  }

  @override
  Future<void> put(LocalTable table, Map<String, Object?> row) async {
    await _db.insert(table.sqlName, row,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<Map<String, Object?>>> between(
    LocalTable table, {
    required String patientId,
    required DateTime from,
    required DateTime to,
  }) {
    final c = table.timeColumn;
    return _db.query(
      table.sqlName,
      where: 'patient_id = ? AND $c >= ? AND $c < ?',
      whereArgs: <Object?>[
        patientId,
        from.millisecondsSinceEpoch,
        to.millisecondsSinceEpoch,
      ],
      orderBy: '$c ASC',
    );
  }

  @override
  Future<List<Map<String, Object?>>> unsynced(
    LocalTable table, {
    int limit = 200,
    String? patientId,
  }) {
    return _db.query(
      table.sqlName,
      where: patientId == null
          ? 'sync_status NOT IN (?, ?)'
          : 'sync_status NOT IN (?, ?) AND patient_id = ?',
      whereArgs: <Object?>[
        SyncStatus.synced.name,
        SyncStatus.quarantined.name,
        if (patientId != null) patientId,
      ],
      orderBy: table == LocalTable.alerts
          ? "CASE WHEN type = 'sos' THEN 0 ELSE 1 END, created_at ASC"
          : 'created_at ASC',
      limit: limit,
    );
  }

  @override
  Future<void> markStatus(
    LocalTable table,
    Iterable<String> ids,
    SyncStatus status,
  ) async {
    final list = ids.toList();

    if (list.isEmpty) return;

    // Traiter les identifiants par lots pour respecter
    // la limite des paramètres SQLite.
    for (var i = 0; i < list.length; i += 400) {
      final end = i + 400 > list.length ? list.length : i + 400;
      final chunk = list.sublist(i, end);
      final marks = List.filled(chunk.length, '?').join(',');

      await _db.rawUpdate(
        'UPDATE ${table.sqlName} '
        'SET sync_status = ? WHERE id IN ($marks)',
        <Object?>[status.name, ...chunk],
      );
    }
  }

  @override
  Future<void> markSynced(LocalTable table, Iterable<String> ids) async {
    final list = ids.toList();
    // SQLite limite le nombre de paramètres : on traite par paquets.
    for (var i = 0; i < list.length; i += 400) {
      final end = i + 400 > list.length ? list.length : i + 400;
      final chunk = list.sublist(i, end);
      final marks = List.filled(chunk.length, '?').join(',');
      await _db.rawUpdate(
        'UPDATE ${table.sqlName} SET sync_status = ? WHERE id IN ($marks)',
        <Object?>[SyncStatus.synced.name, ...chunk],
      );
    }
  }

  @override
  Future<int> purgeSynced(LocalTable table, {required DateTime before}) {
    return _db.delete(
      table.sqlName,
      where: 'sync_status = ? AND ${table.timeColumn} < ?',
      whereArgs: <Object?>[
        SyncStatus.synced.name,
        before.millisecondsSinceEpoch,
      ],
    );
  }

  @override
  Future<int> count(LocalTable table, {SyncStatus? status}) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) FROM ${table.sqlName}'
      '${status == null ? '' : ' WHERE sync_status = ?'}',
      status == null ? null : <Object?>[status.name],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  @override
  Future<void> close() => _db.close();
}
