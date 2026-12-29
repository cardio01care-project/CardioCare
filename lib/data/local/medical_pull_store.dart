import 'local_store.dart';

abstract interface class MedicalPullStore {
  Future<bool> mergePulled(
    LocalTable table,
    Map<String, Object?> row, {
    required String patientId,
    int? serverRevision,
  });
}

class MedicalPullRow {
  static List<String> columns(LocalTable table) {
    return switch (table) {
      LocalTable.measurements => [
          'id',
          'patient_id',
          'bpm',
          'simulated',
          'measured_at',
          'created_at',
          'updated_at',
          'sync_status',
        ],
      LocalTable.alerts => [
          'id',
          'patient_id',
          'patient_name',
          'type',
          'severity',
          'bpm',
          'duration_s',
          'rule',
          'low',
          'high',
          'status',
          'note',
          'position',
          'simulated',
          'occurred_at',
          'created_at',
          'updated_at',
          'sync_status',
        ],
      LocalTable.symptoms => [
          'id',
          'patient_id',
          'symptoms',
          'comment',
          'alert_id',
          'noted_at',
          'created_at',
          'updated_at',
          'sync_status',
        ],
    };
  }

  static Map<String, Object?> validate(
    LocalTable table,
    Map<String, Object?> row,
    String patientId,
  ) {
    final id = row['id'];

    if (patientId.isEmpty ||
        row['patient_id'] != patientId ||
        id is! String ||
        id.isEmpty ||
        row['sync_status'] != SyncStatus.synced.name) {
      throw ArgumentError('Invalid medical pull row.');
    }

    final fields = columns(table);

    if (fields.any((key) => !row.containsKey(key)) ||
        row['created_at'] is! int ||
        row['updated_at'] is! int ||
        row[table.timeColumn] is! int) {
      throw ArgumentError('Incomplete medical pull row.');
    }

    return {
      for (final field in fields) field: row[field],
    };
  }

  static String mergeSql(LocalTable table) {
    final name = table.sqlName;
    final fields = columns(table);

    final placeholders = List.filled(fields.length, '?').join(', ');

    final updates = fields
        .where((field) => field != 'id' && field != 'patient_id')
        .map((field) => '$field = excluded.$field')
        .join(', ');

    return '''
INSERT INTO $name (${fields.join(', ')})
VALUES ($placeholders)
ON CONFLICT(id) DO UPDATE SET $updates
WHERE $name.patient_id = excluded.patient_id
AND $name.sync_status = 'synced'
''';
  }

  static List<Object?> arguments(
    LocalTable table,
    Map<String, Object?> row,
  ) {
    return [
      for (final field in columns(table)) row[field],
    ];
  }
}
