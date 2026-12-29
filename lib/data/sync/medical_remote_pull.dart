import '../local/local_db.dart';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/account_access.dart';
import '../local/local_store.dart';
import '../local/medical_pull_store.dart';
import '../models.dart';
import 'sync_service.dart';

class MedicalRemotePull {
  MedicalRemotePull(this._client, this._store);

  final SupabaseClient _client;
  final MedicalPullStore _store;

  bool _running = false;

  static int _milliseconds(Object? value) {
    if (value is! String) {
      throw const FormatException('Date serveur absente.');
    }

    final date = DateTime.parse(value);

    if (!date.isUtc) {
      throw const FormatException('Date serveur sans fuseau.');
    }

    return date.millisecondsSinceEpoch;
  }

  static Map<String, Object?> toLocal(
    LocalTable table,
    Map<String, Object?> row, {
    required String patientId,
  }) {
    final local = Map<String, Object?>.of(row);

    for (final column in [
      table.timeColumn,
      'created_at',
      'updated_at',
    ]) {
      local[column] = _milliseconds(row[column]);
    }

    local['sync_status'] = SyncStatus.synced.name;

    switch (table) {
      case LocalTable.measurements:
      case LocalTable.alerts:
        final simulated = row['simulated'];

        if (simulated is! bool) {
          throw const FormatException('Booleen serveur invalide.');
        }

        local['simulated'] = simulated ? 1 : 0;
        break;

      case LocalTable.symptoms:
        final symptoms = row['symptoms'];

        if (symptoms is! List || symptoms.any((item) => item is! String)) {
          throw const FormatException('Symptomes invalides.');
        }

        local['symptoms'] = jsonEncode(symptoms);
        break;
    }

    return MedicalPullRow.validate(
      table,
      local,
      patientId,
    );
  }

  Future<int> pullPatient({
    required String patientId,
    required int permissionsVersion,
    required bool Function() sessionIsCurrent,
    LocalDb? checkpoints,
    String checkpointScope = '',
    int pageSize = 200,
  }) async {
    if (_running) {
      throw StateError('PULL deja en cours.');
    }

    if (patientId.isEmpty ||
        permissionsVersion < 1 ||
        pageSize < 1 ||
        pageSize > 500) {
      throw ArgumentError('Parametres PULL invalides.');
    }

    if (checkpoints != null &&
        (checkpointScope.isEmpty || !identical(checkpoints, _store))) {
      throw ArgumentError('Stockage du curseur invalide.');
    }

    final session = _client.auth.currentSession;

    if (session == null || session.user.id != patientId) {
      throw const SyncDenied();
    }

    bool isCurrent() =>
        sessionIsCurrent() &&
        _client.auth.currentUser?.id == patientId &&
        _client.auth.currentSession?.accessToken == session.accessToken;

    Future<void> authorize() async {
      if (!isCurrent()) throw const SyncDenied();

      final access = await AccountAccess.verify(
        _client,
        session,
      ).timeout(const Duration(seconds: 20));

      if (!isCurrent() ||
          access == null ||
          access.id != patientId ||
          access.role != Role.patient ||
          access.version != permissionsVersion) {
        throw const SyncDenied();
      }
    }

    _running = true;
    var received = 0;
    final blocked = <LocalTable>[];

    try {
      for (final table in LocalTable.values) {
        final key = 'medical_pull_cursor_v1:$checkpointScope:${table.sqlName}';

        final saved = await checkpoints?.cacheGet(
          patientId,
          key,
        );

        var revisionCursor = int.tryParse(saved?.$1 ?? '0') ?? 0;

        if (revisionCursor < 0) {
          revisionCursor = 0;
        }

        String? idCursor;

        while (true) {
          await authorize();

          var query =
              _client.from(table.sqlName).select().eq('patient_id', patientId);

          if (checkpoints != null) {
            query = query.gt(
              'sync_revision',
              revisionCursor,
            );
          } else if (idCursor != null) {
            query = query.gt('id', idCursor);
          }

          final rows = await query
              .order(
                checkpoints == null ? 'id' : 'sync_revision',
                ascending: true,
              )
              .limit(pageSize)
              .timeout(const Duration(seconds: 30));

          if (!isCurrent()) throw const SyncDenied();

          if (rows.isEmpty) break;

          final before = revisionCursor;
          var hasConflict = false;

          for (final row in rows) {
            if (!isCurrent()) throw const SyncDenied();

            final local = toLocal(
              table,
              row,
              patientId: patientId,
            );

            final id = local['id'] as String;
            final revision = row['sync_revision'];

            if (revision is! int || revision < 1) {
              throw const FormatException(
                'Revision serveur invalide.',
              );
            }

            if (checkpoints != null) {
              if (revision <= revisionCursor) {
                throw StateError('Ordre des revisions invalide.');
              }
            } else if (idCursor != null && id.compareTo(idCursor) <= 0) {
              throw StateError('Pagination invalide.');
            }

            final consumed = await _store.mergePulled(
              table,
              local,
              patientId: patientId,
              serverRevision: revision,
            );

            if (!isCurrent()) throw const SyncDenied();

            if (checkpoints != null) {
              if (!consumed) {
                hasConflict = true;
                blocked.add(table);
                break;
              }

              revisionCursor = revision;
            }

            idCursor = id;
            received++;
          }

          if (checkpoints != null && revisionCursor > before) {
            if (!isCurrent()) throw const SyncDenied();

            await checkpoints.cachePut(
              patientId,
              key,
              revisionCursor.toString(),
              DateTime.now().millisecondsSinceEpoch,
            );
          }

          if (hasConflict) break;
        }
      }

      if (!isCurrent()) throw const SyncDenied();

      if (blocked.isNotEmpty) {
        throw StateError(
          'PULL incomplet : modifications locales protegees.',
        );
      }

      return received;
    } finally {
      _running = false;
    }
  }
}
