// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// **************************************************************************
// FloorGenerator
// **************************************************************************

abstract class $AppDatabaseBuilderContract {
  /// Adds migrations to the builder.
  $AppDatabaseBuilderContract addMigrations(List<Migration> migrations);

  /// Adds a database [Callback] to the builder.
  $AppDatabaseBuilderContract addCallback(Callback callback);

  /// Creates the database and initializes it.
  Future<AppDatabase> build();
}

// ignore: avoid_classes_with_only_static_members
class $FloorAppDatabase {
  /// Creates a database builder for a persistent database.
  /// Once a database is built, you should keep a reference to it and re-use it.
  static $AppDatabaseBuilderContract databaseBuilder(String name) =>
      _$AppDatabaseBuilder(name);

  /// Creates a database builder for an in memory database.
  /// Information stored in an in memory database disappears when the process is killed.
  /// Once a database is built, you should keep a reference to it and re-use it.
  static $AppDatabaseBuilderContract inMemoryDatabaseBuilder() =>
      _$AppDatabaseBuilder(null);
}

class _$AppDatabaseBuilder implements $AppDatabaseBuilderContract {
  _$AppDatabaseBuilder(this.name);

  final String? name;

  final List<Migration> _migrations = [];

  Callback? _callback;

  @override
  $AppDatabaseBuilderContract addMigrations(List<Migration> migrations) {
    _migrations.addAll(migrations);
    return this;
  }

  @override
  $AppDatabaseBuilderContract addCallback(Callback callback) {
    _callback = callback;
    return this;
  }

  @override
  Future<AppDatabase> build() async {
    final path = name != null
        ? await sqfliteDatabaseFactory.getDatabasePath(name!)
        : ':memory:';
    final database = _$AppDatabase();
    database.database = await database.open(
      path,
      _migrations,
      _callback,
    );
    return database;
  }
}

class _$AppDatabase extends AppDatabase {
  _$AppDatabase([StreamController<String>? listener]) {
    changeListener = listener ?? StreamController<String>.broadcast();
  }

  MeasurementDao? _measurementDaoInstance;

  AlertDao? _alertDaoInstance;

  SymptomDao? _symptomDaoInstance;

  SecretaryDao? _secretaryDaoInstance;

  SyncOpDao? _syncOpDaoInstance;

  CacheDao? _cacheDaoInstance;

  Future<sqflite.Database> open(
    String path,
    List<Migration> migrations, [
    Callback? callback,
  ]) async {
    final databaseOptions = sqflite.OpenDatabaseOptions(
      version: 2,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
        await callback?.onConfigure?.call(database);
      },
      onOpen: (database) async {
        await callback?.onOpen?.call(database);
      },
      onUpgrade: (database, startVersion, endVersion) async {
        await MigrationAdapter.runMigrations(
            database, startVersion, endVersion, migrations);

        await callback?.onUpgrade?.call(database, startVersion, endVersion);
      },
      onCreate: (database, version) async {
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `measurements` (`id` TEXT NOT NULL, `patient_id` TEXT NOT NULL, `bpm` INTEGER NOT NULL, `simulated` INTEGER NOT NULL, `measured_at` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `alerts` (`id` TEXT NOT NULL, `patient_id` TEXT NOT NULL, `patient_name` TEXT NOT NULL, `type` TEXT NOT NULL, `severity` TEXT NOT NULL, `bpm` INTEGER, `duration_s` INTEGER NOT NULL, `rule` TEXT, `low` INTEGER, `high` INTEGER, `status` TEXT NOT NULL, `note` TEXT, `position` TEXT, `simulated` INTEGER NOT NULL, `occurred_at` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `symptoms` (`id` TEXT NOT NULL, `patient_id` TEXT NOT NULL, `symptoms` TEXT NOT NULL, `comment` TEXT NOT NULL, `alert_id` TEXT, `noted_at` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `sec_patients` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `name` TEXT NOT NULL, `contact` TEXT NOT NULL, `doctor` TEXT NOT NULL, `state` TEXT NOT NULL, `age` INTEGER, `sex` TEXT, `conditions` TEXT NOT NULL, `code` TEXT, `code_expires_at` INTEGER, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `sec_requests` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `patient_name` TEXT NOT NULL, `doctor` TEXT NOT NULL, `requested_at` INTEGER NOT NULL, `state` TEXT NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `sec_alerts` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `patient_name` TEXT NOT NULL, `title` TEXT NOT NULL, `critical` INTEGER NOT NULL, `occurred_at` INTEGER NOT NULL, `follow_up` TEXT NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `sync_status` TEXT NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `sync_queue` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `kind` TEXT NOT NULL, `payload` TEXT NOT NULL, `attempts` INTEGER NOT NULL, `last_error` TEXT, `next_retry_at` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, PRIMARY KEY (`id`))');
        await database.execute(
            'CREATE TABLE IF NOT EXISTS `cache_entries` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, `content` TEXT NOT NULL, `cached_at` INTEGER NOT NULL, PRIMARY KEY (`id`))');

        await callback?.onCreate?.call(database, version);
      },
    );
    return sqfliteDatabaseFactory.openDatabase(path, options: databaseOptions);
  }

  @override
  MeasurementDao get measurementDao {
    return _measurementDaoInstance ??=
        _$MeasurementDao(database, changeListener);
  }

  @override
  AlertDao get alertDao {
    return _alertDaoInstance ??= _$AlertDao(database, changeListener);
  }

  @override
  SymptomDao get symptomDao {
    return _symptomDaoInstance ??= _$SymptomDao(database, changeListener);
  }

  @override
  SecretaryDao get secretaryDao {
    return _secretaryDaoInstance ??= _$SecretaryDao(database, changeListener);
  }

  @override
  SyncOpDao get syncOpDao {
    return _syncOpDaoInstance ??= _$SyncOpDao(database, changeListener);
  }

  @override
  CacheDao get cacheDao {
    return _cacheDaoInstance ??= _$CacheDao(database, changeListener);
  }
}

class _$MeasurementDao extends MeasurementDao {
  _$MeasurementDao(
    this.database,
    this.changeListener,
  )   : _queryAdapter = QueryAdapter(database),
        _measurementEntityInsertionAdapter = InsertionAdapter(
            database,
            'measurements',
            (MeasurementEntity item) => <String, Object?>{
                  'id': item.id,
                  'patient_id': item.patientId,
                  'bpm': item.bpm,
                  'simulated': item.simulated,
                  'measured_at': item.measuredAt,
                  'created_at': item.createdAt,
                  'updated_at': item.updatedAt,
                  'sync_status': item.syncStatus
                });

  final sqflite.DatabaseExecutor database;

  final StreamController<String> changeListener;

  final QueryAdapter _queryAdapter;

  final InsertionAdapter<MeasurementEntity> _measurementEntityInsertionAdapter;

  @override
  Future<List<MeasurementEntity>> between(
    String patientId,
    int from,
    int to,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM measurements WHERE patient_id = ?1 AND measured_at >= ?2 AND measured_at < ?3 ORDER BY measured_at ASC',
        mapper: (Map<String, Object?> row) => MeasurementEntity(row['id'] as String, row['patient_id'] as String, row['bpm'] as int, row['simulated'] as int, row['measured_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [patientId, from, to]);
  }

  @override
  Future<List<MeasurementEntity>> unsynced(
    String synced,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM measurements WHERE sync_status != ?1 ORDER BY created_at ASC LIMIT ?2',
        mapper: (Map<String, Object?> row) => MeasurementEntity(row['id'] as String, row['patient_id'] as String, row['bpm'] as int, row['simulated'] as int, row['measured_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [synced, limit]);
  }

  @override
  Future<List<MeasurementEntity>> unsyncedFor(
    String synced,
    String patientId,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM measurements WHERE sync_status != ?1 AND patient_id = ?2 ORDER BY created_at ASC LIMIT ?3',
        mapper: (Map<String, Object?> row) => MeasurementEntity(row['id'] as String, row['patient_id'] as String, row['bpm'] as int, row['simulated'] as int, row['measured_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [synced, patientId, limit]);
  }

  @override
  Future<void> setStatus(
    String status,
    List<String> ids,
  ) async {
    const offset = 2;
    final _sqliteVariablesForIds =
        Iterable<String>.generate(ids.length, (i) => '?${i + offset}')
            .join(',');
    await _queryAdapter.queryNoReturn(
        'UPDATE measurements SET sync_status = ?1 WHERE id IN (' +
            _sqliteVariablesForIds +
            ')',
        arguments: [status, ...ids]);
  }

  @override
  Future<void> resetStatus(
    String from,
    String to,
    String patientId,
  ) async {
    await _queryAdapter.queryNoReturn(
        'UPDATE measurements SET sync_status = ?2 WHERE sync_status = ?1 AND patient_id = ?3',
        arguments: [from, to, patientId]);
  }

  @override
  Future<int?> countPurgeable(
    String synced,
    int before,
  ) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM measurements WHERE sync_status = ?1 AND measured_at < ?2',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [synced, before]);
  }

  @override
  Future<void> purgeSynced(
    String synced,
    int before,
  ) async {
    await _queryAdapter.queryNoReturn(
        'DELETE FROM measurements WHERE sync_status = ?1 AND measured_at < ?2',
        arguments: [synced, before]);
  }

  @override
  Future<int?> countAll() async {
    return _queryAdapter.query('SELECT COUNT(*) FROM measurements',
        mapper: (Map<String, Object?> row) => row.values.first as int);
  }

  @override
  Future<int?> countByStatus(String status) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM measurements WHERE sync_status = ?1',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [status]);
  }

  @override
  Future<void> put(MeasurementEntity row) async {
    await _measurementEntityInsertionAdapter.insert(
        row, OnConflictStrategy.replace);
  }
}

class _$AlertDao extends AlertDao {
  _$AlertDao(
    this.database,
    this.changeListener,
  )   : _queryAdapter = QueryAdapter(database),
        _alertEntityInsertionAdapter = InsertionAdapter(
            database,
            'alerts',
            (AlertEntity item) => <String, Object?>{
                  'id': item.id,
                  'patient_id': item.patientId,
                  'patient_name': item.patientName,
                  'type': item.type,
                  'severity': item.severity,
                  'bpm': item.bpm,
                  'duration_s': item.durationS,
                  'rule': item.rule,
                  'low': item.low,
                  'high': item.high,
                  'status': item.status,
                  'note': item.note,
                  'position': item.position,
                  'simulated': item.simulated,
                  'occurred_at': item.occurredAt,
                  'created_at': item.createdAt,
                  'updated_at': item.updatedAt,
                  'sync_status': item.syncStatus
                });

  final sqflite.DatabaseExecutor database;

  final StreamController<String> changeListener;

  final QueryAdapter _queryAdapter;

  final InsertionAdapter<AlertEntity> _alertEntityInsertionAdapter;

  @override
  Future<List<AlertEntity>> between(
    String patientId,
    int from,
    int to,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM alerts WHERE patient_id = ?1 AND occurred_at >= ?2 AND occurred_at < ?3 ORDER BY occurred_at ASC',
        mapper: (Map<String, Object?> row) => AlertEntity(row['id'] as String, row['patient_id'] as String, row['patient_name'] as String, row['type'] as String, row['severity'] as String, row['bpm'] as int?, row['duration_s'] as int, row['rule'] as String?, row['low'] as int?, row['high'] as int?, row['status'] as String, row['note'] as String?, row['position'] as String?, row['simulated'] as int, row['occurred_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [patientId, from, to]);
  }

  @override
  Future<List<AlertEntity>> unsynced(
    String synced,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM alerts WHERE sync_status != ?1 ORDER BY created_at ASC LIMIT ?2',
        mapper: (Map<String, Object?> row) => AlertEntity(row['id'] as String, row['patient_id'] as String, row['patient_name'] as String, row['type'] as String, row['severity'] as String, row['bpm'] as int?, row['duration_s'] as int, row['rule'] as String?, row['low'] as int?, row['high'] as int?, row['status'] as String, row['note'] as String?, row['position'] as String?, row['simulated'] as int, row['occurred_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [synced, limit]);
  }

  @override
  Future<List<AlertEntity>> unsyncedFor(
    String synced,
    String patientId,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM alerts WHERE sync_status != ?1 AND patient_id = ?2 ORDER BY created_at ASC LIMIT ?3',
        mapper: (Map<String, Object?> row) => AlertEntity(row['id'] as String, row['patient_id'] as String, row['patient_name'] as String, row['type'] as String, row['severity'] as String, row['bpm'] as int?, row['duration_s'] as int, row['rule'] as String?, row['low'] as int?, row['high'] as int?, row['status'] as String, row['note'] as String?, row['position'] as String?, row['simulated'] as int, row['occurred_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [synced, patientId, limit]);
  }

  @override
  Future<void> setStatus(
    String status,
    List<String> ids,
  ) async {
    const offset = 2;
    final _sqliteVariablesForIds =
        Iterable<String>.generate(ids.length, (i) => '?${i + offset}')
            .join(',');
    await _queryAdapter.queryNoReturn(
        'UPDATE alerts SET sync_status = ?1 WHERE id IN (' +
            _sqliteVariablesForIds +
            ')',
        arguments: [status, ...ids]);
  }

  @override
  Future<void> resetStatus(
    String from,
    String to,
    String patientId,
  ) async {
    await _queryAdapter.queryNoReturn(
        'UPDATE alerts SET sync_status = ?2 WHERE sync_status = ?1 AND patient_id = ?3',
        arguments: [from, to, patientId]);
  }

  @override
  Future<int?> countPurgeable(
    String synced,
    int before,
  ) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM alerts WHERE sync_status = ?1 AND occurred_at < ?2',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [synced, before]);
  }

  @override
  Future<void> purgeSynced(
    String synced,
    int before,
  ) async {
    await _queryAdapter.queryNoReturn(
        'DELETE FROM alerts WHERE sync_status = ?1 AND occurred_at < ?2',
        arguments: [synced, before]);
  }

  @override
  Future<int?> countAll() async {
    return _queryAdapter.query('SELECT COUNT(*) FROM alerts',
        mapper: (Map<String, Object?> row) => row.values.first as int);
  }

  @override
  Future<int?> countByStatus(String status) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM alerts WHERE sync_status = ?1',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [status]);
  }

  @override
  Future<void> put(AlertEntity row) async {
    await _alertEntityInsertionAdapter.insert(row, OnConflictStrategy.replace);
  }
}

class _$SymptomDao extends SymptomDao {
  _$SymptomDao(
    this.database,
    this.changeListener,
  )   : _queryAdapter = QueryAdapter(database),
        _symptomEntityInsertionAdapter = InsertionAdapter(
            database,
            'symptoms',
            (SymptomEntity item) => <String, Object?>{
                  'id': item.id,
                  'patient_id': item.patientId,
                  'symptoms': item.symptoms,
                  'comment': item.comment,
                  'alert_id': item.alertId,
                  'noted_at': item.notedAt,
                  'created_at': item.createdAt,
                  'updated_at': item.updatedAt,
                  'sync_status': item.syncStatus
                });

  final sqflite.DatabaseExecutor database;

  final StreamController<String> changeListener;

  final QueryAdapter _queryAdapter;

  final InsertionAdapter<SymptomEntity> _symptomEntityInsertionAdapter;

  @override
  Future<List<SymptomEntity>> between(
    String patientId,
    int from,
    int to,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM symptoms WHERE patient_id = ?1 AND noted_at >= ?2 AND noted_at < ?3 ORDER BY noted_at ASC',
        mapper: (Map<String, Object?> row) => SymptomEntity(row['id'] as String, row['patient_id'] as String, row['symptoms'] as String, row['comment'] as String, row['alert_id'] as String?, row['noted_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [patientId, from, to]);
  }

  @override
  Future<List<SymptomEntity>> unsynced(
    String synced,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM symptoms WHERE sync_status != ?1 ORDER BY created_at ASC LIMIT ?2',
        mapper: (Map<String, Object?> row) => SymptomEntity(row['id'] as String, row['patient_id'] as String, row['symptoms'] as String, row['comment'] as String, row['alert_id'] as String?, row['noted_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [synced, limit]);
  }

  @override
  Future<List<SymptomEntity>> unsyncedFor(
    String synced,
    String patientId,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM symptoms WHERE sync_status != ?1 AND patient_id = ?2 ORDER BY created_at ASC LIMIT ?3',
        mapper: (Map<String, Object?> row) => SymptomEntity(row['id'] as String, row['patient_id'] as String, row['symptoms'] as String, row['comment'] as String, row['alert_id'] as String?, row['noted_at'] as int, row['created_at'] as int, row['updated_at'] as int, row['sync_status'] as String),
        arguments: [synced, patientId, limit]);
  }

  @override
  Future<void> setStatus(
    String status,
    List<String> ids,
  ) async {
    const offset = 2;
    final _sqliteVariablesForIds =
        Iterable<String>.generate(ids.length, (i) => '?${i + offset}')
            .join(',');
    await _queryAdapter.queryNoReturn(
        'UPDATE symptoms SET sync_status = ?1 WHERE id IN (' +
            _sqliteVariablesForIds +
            ')',
        arguments: [status, ...ids]);
  }

  @override
  Future<void> resetStatus(
    String from,
    String to,
    String patientId,
  ) async {
    await _queryAdapter.queryNoReturn(
        'UPDATE symptoms SET sync_status = ?2 WHERE sync_status = ?1 AND patient_id = ?3',
        arguments: [from, to, patientId]);
  }

  @override
  Future<int?> countPurgeable(
    String synced,
    int before,
  ) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM symptoms WHERE sync_status = ?1 AND noted_at < ?2',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [synced, before]);
  }

  @override
  Future<void> purgeSynced(
    String synced,
    int before,
  ) async {
    await _queryAdapter.queryNoReturn(
        'DELETE FROM symptoms WHERE sync_status = ?1 AND noted_at < ?2',
        arguments: [synced, before]);
  }

  @override
  Future<int?> countAll() async {
    return _queryAdapter.query('SELECT COUNT(*) FROM symptoms',
        mapper: (Map<String, Object?> row) => row.values.first as int);
  }

  @override
  Future<int?> countByStatus(String status) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM symptoms WHERE sync_status = ?1',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [status]);
  }

  @override
  Future<void> put(SymptomEntity row) async {
    await _symptomEntityInsertionAdapter.insert(
        row, OnConflictStrategy.replace);
  }
}

class _$SecretaryDao extends SecretaryDao {
  _$SecretaryDao(
    this.database,
    this.changeListener,
  )   : _queryAdapter = QueryAdapter(database),
        _secPatientEntityInsertionAdapter = InsertionAdapter(
            database,
            'sec_patients',
            (SecPatientEntity item) => <String, Object?>{
                  'id': item.id,
                  'user_id': item.userId,
                  'name': item.name,
                  'contact': item.contact,
                  'doctor': item.doctor,
                  'state': item.state,
                  'age': item.age,
                  'sex': item.sex,
                  'conditions': item.conditions,
                  'code': item.code,
                  'code_expires_at': item.codeExpiresAt,
                  'created_at': item.createdAt,
                  'updated_at': item.updatedAt,
                  'sync_status': item.syncStatus
                }),
        _secRequestEntityInsertionAdapter = InsertionAdapter(
            database,
            'sec_requests',
            (SecRequestEntity item) => <String, Object?>{
                  'id': item.id,
                  'user_id': item.userId,
                  'patient_name': item.patientName,
                  'doctor': item.doctor,
                  'requested_at': item.requestedAt,
                  'state': item.state,
                  'created_at': item.createdAt,
                  'updated_at': item.updatedAt,
                  'sync_status': item.syncStatus
                }),
        _secAlertEntityInsertionAdapter = InsertionAdapter(
            database,
            'sec_alerts',
            (SecAlertEntity item) => <String, Object?>{
                  'id': item.id,
                  'user_id': item.userId,
                  'patient_name': item.patientName,
                  'title': item.title,
                  'critical': item.critical,
                  'occurred_at': item.occurredAt,
                  'follow_up': item.followUp,
                  'created_at': item.createdAt,
                  'updated_at': item.updatedAt,
                  'sync_status': item.syncStatus
                });

  final sqflite.DatabaseExecutor database;

  final StreamController<String> changeListener;

  final QueryAdapter _queryAdapter;

  final InsertionAdapter<SecPatientEntity> _secPatientEntityInsertionAdapter;

  final InsertionAdapter<SecRequestEntity> _secRequestEntityInsertionAdapter;

  final InsertionAdapter<SecAlertEntity> _secAlertEntityInsertionAdapter;

  @override
  Future<List<SecPatientEntity>> patients(String userId) async {
    return _queryAdapter.queryList(
        'SELECT * FROM sec_patients WHERE user_id = ?1 ORDER BY created_at ASC',
        mapper: (Map<String, Object?> row) => SecPatientEntity(
            row['id'] as String,
            row['user_id'] as String,
            row['name'] as String,
            row['contact'] as String,
            row['doctor'] as String,
            row['state'] as String,
            row['age'] as int?,
            row['sex'] as String?,
            row['conditions'] as String,
            row['code'] as String?,
            row['code_expires_at'] as int?,
            row['created_at'] as int,
            row['updated_at'] as int,
            row['sync_status'] as String),
        arguments: [userId]);
  }

  @override
  Future<List<SecRequestEntity>> requests(String userId) async {
    return _queryAdapter.queryList(
        'SELECT * FROM sec_requests WHERE user_id = ?1 ORDER BY created_at ASC',
        mapper: (Map<String, Object?> row) => SecRequestEntity(
            row['id'] as String,
            row['user_id'] as String,
            row['patient_name'] as String,
            row['doctor'] as String,
            row['requested_at'] as int,
            row['state'] as String,
            row['created_at'] as int,
            row['updated_at'] as int,
            row['sync_status'] as String),
        arguments: [userId]);
  }

  @override
  Future<List<SecAlertEntity>> alerts(String userId) async {
    return _queryAdapter.queryList(
        'SELECT * FROM sec_alerts WHERE user_id = ?1 ORDER BY created_at ASC',
        mapper: (Map<String, Object?> row) => SecAlertEntity(
            row['id'] as String,
            row['user_id'] as String,
            row['patient_name'] as String,
            row['title'] as String,
            row['critical'] as int,
            row['occurred_at'] as int,
            row['follow_up'] as String,
            row['created_at'] as int,
            row['updated_at'] as int,
            row['sync_status'] as String),
        arguments: [userId]);
  }

  @override
  Future<void> putPatient(SecPatientEntity row) async {
    await _secPatientEntityInsertionAdapter.insert(
        row, OnConflictStrategy.replace);
  }

  @override
  Future<void> putRequest(SecRequestEntity row) async {
    await _secRequestEntityInsertionAdapter.insert(
        row, OnConflictStrategy.replace);
  }

  @override
  Future<void> putAlert(SecAlertEntity row) async {
    await _secAlertEntityInsertionAdapter.insert(
        row, OnConflictStrategy.replace);
  }
}

class _$SyncOpDao extends SyncOpDao {
  _$SyncOpDao(
    this.database,
    this.changeListener,
  )   : _queryAdapter = QueryAdapter(database),
        _syncOpEntityInsertionAdapter = InsertionAdapter(
            database,
            'sync_queue',
            (SyncOpEntity item) => <String, Object?>{
                  'id': item.id,
                  'user_id': item.userId,
                  'kind': item.kind,
                  'payload': item.payload,
                  'attempts': item.attempts,
                  'last_error': item.lastError,
                  'next_retry_at': item.nextRetryAt,
                  'created_at': item.createdAt
                });

  final sqflite.DatabaseExecutor database;

  final StreamController<String> changeListener;

  final QueryAdapter _queryAdapter;

  final InsertionAdapter<SyncOpEntity> _syncOpEntityInsertionAdapter;

  @override
  Future<List<SyncOpEntity>> due(
    String userId,
    int now,
    int limit,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM sync_queue WHERE user_id = ?1 AND next_retry_at <= ?2 ORDER BY created_at ASC LIMIT ?3',
        mapper: (Map<String, Object?> row) => SyncOpEntity(row['id'] as String, row['user_id'] as String, row['kind'] as String, row['payload'] as String, row['attempts'] as int, row['last_error'] as String?, row['next_retry_at'] as int, row['created_at'] as int),
        arguments: [userId, now, limit]);
  }

  @override
  Future<void> done(String id) async {
    await _queryAdapter
        .queryNoReturn('DELETE FROM sync_queue WHERE id = ?1', arguments: [id]);
  }

  @override
  Future<void> fail(
    String id,
    String error,
    int next,
  ) async {
    await _queryAdapter.queryNoReturn(
        'UPDATE sync_queue SET attempts = attempts + 1, last_error = ?2, next_retry_at = ?3 WHERE id = ?1',
        arguments: [id, error, next]);
  }

  @override
  Future<int?> count(String userId) async {
    return _queryAdapter.query(
        'SELECT COUNT(*) FROM sync_queue WHERE user_id = ?1',
        mapper: (Map<String, Object?> row) => row.values.first as int,
        arguments: [userId]);
  }

  @override
  Future<List<SyncOpEntity>> allOfKind(
    String userId,
    String kind,
  ) async {
    return _queryAdapter.queryList(
        'SELECT * FROM sync_queue WHERE user_id = ?1 AND kind = ?2 ORDER BY created_at ASC',
        mapper: (Map<String, Object?> row) => SyncOpEntity(row['id'] as String, row['user_id'] as String, row['kind'] as String, row['payload'] as String, row['attempts'] as int, row['last_error'] as String?, row['next_retry_at'] as int, row['created_at'] as int),
        arguments: [userId, kind]);
  }

  @override
  Future<void> put(SyncOpEntity row) async {
    await _syncOpEntityInsertionAdapter.insert(row, OnConflictStrategy.replace);
  }
}

class _$CacheDao extends CacheDao {
  _$CacheDao(
    this.database,
    this.changeListener,
  )   : _queryAdapter = QueryAdapter(database),
        _cacheEntryEntityInsertionAdapter = InsertionAdapter(
            database,
            'cache_entries',
            (CacheEntryEntity item) => <String, Object?>{
                  'id': item.id,
                  'user_id': item.userId,
                  'content': item.content,
                  'cached_at': item.cachedAt
                });

  final sqflite.DatabaseExecutor database;

  final StreamController<String> changeListener;

  final QueryAdapter _queryAdapter;

  final InsertionAdapter<CacheEntryEntity> _cacheEntryEntityInsertionAdapter;

  @override
  Future<CacheEntryEntity?> get(String id) async {
    return _queryAdapter.query('SELECT * FROM cache_entries WHERE id = ?1',
        mapper: (Map<String, Object?> row) => CacheEntryEntity(
            row['id'] as String,
            row['user_id'] as String,
            row['content'] as String,
            row['cached_at'] as int),
        arguments: [id]);
  }

  @override
  Future<void> put(CacheEntryEntity row) async {
    await _cacheEntryEntityInsertionAdapter.insert(
        row, OnConflictStrategy.replace);
  }
}
