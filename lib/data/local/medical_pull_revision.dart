import 'package:sqflite/sqflite.dart';

import 'local_store.dart';
import 'medical_pull_store.dart';

class MedicalPullRevision {
  static void validate(int? revision) {
    if (revision != null && revision < 1) {
      throw ArgumentError('Revision serveur invalide.');
    }
  }

  static Future<bool> merge(
    DatabaseExecutor db,
    LocalTable table,
    Map<String, Object?> row,
    int? revision,
  ) async {
    validate(revision);

    if (db is! Database) {
      throw StateError(
        'Une base SQLite transactionnelle est obligatoire.',
      );
    }

    final id = row['id'] as String;
    final patient = row['patient_id'] as String;

    return db.transaction<bool>((txn) async {
      await txn.execute('''
CREATE TABLE IF NOT EXISTS medical_pull_revisions (
  table_name TEXT NOT NULL,
  row_id TEXT NOT NULL,
  patient_id TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision > 0),
  PRIMARY KEY (table_name, row_id)
)
''');

      final existing = await txn.query(
        table.sqlName,
        columns: ['patient_id', 'sync_status'],
        where: 'id = ?',
        whereArgs: [id],
      );

      if (existing.isNotEmpty &&
          (existing.first['patient_id'] != patient ||
              existing.first['sync_status'] != 'synced')) {
        return false;
      }

      final versions = await txn.query(
        'medical_pull_revisions',
        where: 'table_name = ? AND row_id = ?',
        whereArgs: [table.sqlName, id],
      );

      if (versions.isNotEmpty) {
        final previous = versions.first;
        final oldRevision = previous['revision'] as int;

        if (previous['patient_id'] != patient || revision == null) {
          return false;
        }

        if (revision < oldRevision ||
            (revision == oldRevision && existing.isNotEmpty)) {
          return existing.isNotEmpty;
        }
      }

      await txn.execute(
        MedicalPullRow.mergeSql(table),
        MedicalPullRow.arguments(table, row),
      );

      if (revision != null) {
        await txn.insert(
          'medical_pull_revisions',
          {
            'table_name': table.sqlName,
            'row_id': id,
            'patient_id': patient,
            'revision': revision,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      return true;
    });
  }
}
