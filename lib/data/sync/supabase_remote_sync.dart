import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../local/local_store.dart';
import 'sync_service.dart';

/// Envoi des mesures, alertes et symptômes vers Supabase.
///
/// `upsert` sur `id` : renvoyer la même ligne ne crée jamais de doublon. Les
/// `id` renvoyés par `.select('id')` sont ceux que le serveur a réellement
/// enregistrés : seules ces lignes passent à `synced`.
///
/// Tables attendues côté serveur : voir
/// `supabase/migrations/202612030001_sync_tables.sql` (à appliquer par le
/// développeur backend). Tant qu'elles n'existent pas, [SyncUnavailable] est
/// levée et les lignes restent `pending`.
class SupabaseRemoteSync implements RemoteSync {
  SupabaseRemoteSync(this._client);
  final SupabaseClient _client;

  static String _iso(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true)
          .toIso8601String();

  /// Ligne locale → ligne serveur (dates ISO UTC, booléens, pas de statut local).
  static Map<String, Object?> toServer(
      LocalTable table, Map<String, Object?> r) {
    switch (table) {
      case LocalTable.measurements:
        return {
          'id': r['id'],
          'patient_id': r['patient_id'],
          'bpm': r['bpm'],
          'simulated': ((r['simulated'] as int?) ?? 0) == 1,
          'measured_at': _iso(r['measured_at']),
          'created_at': _iso(r['created_at']),
        };
      case LocalTable.alerts:
        return {
          'id': r['id'],
          'patient_id': r['patient_id'],
          'patient_name': r['patient_name'],
          'type': r['type'],
          'severity': r['severity'],
          'bpm': r['bpm'],
          'duration_s': r['duration_s'],
          'rule': r['rule'],
          'low': r['low'],
          'high': r['high'],
          // Medical fields belong to the server, even on replay of old rows.
          'position': r['position'],
          'simulated': ((r['simulated'] as int?) ?? 0) == 1,
          'occurred_at': _iso(r['occurred_at']),
          'created_at': _iso(r['created_at']),
        };
      case LocalTable.symptoms:
        return {
          'id': r['id'],
          'patient_id': r['patient_id'],
          'symptoms': jsonDecode(r['symptoms'] as String),
          'comment': r['comment'],
          'alert_id': r['alert_id'],
          'noted_at': _iso(r['noted_at']),
          'created_at': _iso(r['created_at']),
        };
    }
  }

  @override
  Future<Set<String>> upsert(
      LocalTable table, List<Map<String, Object?>> rows) async {
    try {
      if (table == LocalTable.alerts && rows.isNotEmpty) {
        final user = await _client.auth.getUser();
        if (rows.any((r) => r['patient_id'] != user.user?.id)) {
          throw const SyncDenied();
        }
        // RLS checks the current active role and owner on every write.
      }
      final data = await _client
          .from(table.sqlName)
          .upsert([for (final r in rows) toServer(table, r)], onConflict: 'id')
          .select('id');
      return {for (final r in data) r['id'] as String};
    } on AuthException catch (e) {
      if (e.statusCode == '401' || e.statusCode == '403') {
        throw const SyncDenied();
      }
      rethrow;
    } on PostgrestException catch (e) {
      if (e.code == '42501' || e.code == 'PGRST301' || e.code == 'PGRST303') {
        throw const SyncDenied();
      }
      if (table == LocalTable.measurements && e.code == '23514') {
        throw const SyncMeasurementRejected();
      }
      // 42P01 : table inconnue ; PGRST205 : table absente du cache de schéma.
      if (e.code == '42P01' || e.code == 'PGRST205' || e.code == 'PGRST204') {
        throw SyncUnavailable(e.message);
      }
      rethrow;
    }
  }
}
