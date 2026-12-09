import 'package:floor_community/floor.dart';

import 'entities.dart';

/// DAO Floor : les requêtes SQL de chaque table.
///
/// Le statut « synchronisé » est passé en paramètre (`:synced`) pour rester la
/// seule source de vérité : `SyncStatus`.

@dao
abstract class MeasurementDao {
  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> put(MeasurementEntity row);

  @Query(
      'SELECT * FROM measurements WHERE patient_id = :patientId AND measured_at >= :from AND measured_at < :to ORDER BY measured_at ASC')
  Future<List<MeasurementEntity>> between(String patientId, int from, int to);

  @Query(
      'SELECT * FROM measurements WHERE sync_status != :synced ORDER BY created_at ASC LIMIT :limit')
  Future<List<MeasurementEntity>> unsynced(String synced, int limit);

  @Query(
      'SELECT * FROM measurements WHERE sync_status != :synced AND patient_id = :patientId ORDER BY created_at ASC LIMIT :limit')
  Future<List<MeasurementEntity>> unsyncedFor(String synced, String patientId, int limit);

  @Query('UPDATE measurements SET sync_status = :status WHERE id IN (:ids)')
  Future<void> setStatus(String status, List<String> ids);

  @Query(
      'UPDATE measurements SET sync_status = :to WHERE sync_status = :from AND patient_id = :patientId')
  Future<void> resetStatus(String from, String to, String patientId);

  @Query(
      'SELECT COUNT(*) FROM measurements WHERE sync_status = :synced AND measured_at < :before')
  Future<int?> countPurgeable(String synced, int before);

  @Query(
      'DELETE FROM measurements WHERE sync_status = :synced AND measured_at < :before')
  Future<void> purgeSynced(String synced, int before);

  @Query('SELECT COUNT(*) FROM measurements')
  Future<int?> countAll();

  @Query('SELECT COUNT(*) FROM measurements WHERE sync_status = :status')
  Future<int?> countByStatus(String status);
}

@dao
abstract class AlertDao {
  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> put(AlertEntity row);

  @Query(
      'SELECT * FROM alerts WHERE patient_id = :patientId AND occurred_at >= :from AND occurred_at < :to ORDER BY occurred_at ASC')
  Future<List<AlertEntity>> between(String patientId, int from, int to);

  @Query(
      'SELECT * FROM alerts WHERE sync_status != :synced ORDER BY created_at ASC LIMIT :limit')
  Future<List<AlertEntity>> unsynced(String synced, int limit);

  @Query(
      'SELECT * FROM alerts WHERE sync_status != :synced AND patient_id = :patientId ORDER BY created_at ASC LIMIT :limit')
  Future<List<AlertEntity>> unsyncedFor(String synced, String patientId, int limit);

  @Query('UPDATE alerts SET sync_status = :status WHERE id IN (:ids)')
  Future<void> setStatus(String status, List<String> ids);

  @Query(
      'UPDATE alerts SET sync_status = :to WHERE sync_status = :from AND patient_id = :patientId')
  Future<void> resetStatus(String from, String to, String patientId);

  @Query(
      'SELECT COUNT(*) FROM alerts WHERE sync_status = :synced AND occurred_at < :before')
  Future<int?> countPurgeable(String synced, int before);

  @Query(
      'DELETE FROM alerts WHERE sync_status = :synced AND occurred_at < :before')
  Future<void> purgeSynced(String synced, int before);

  @Query('SELECT COUNT(*) FROM alerts')
  Future<int?> countAll();

  @Query('SELECT COUNT(*) FROM alerts WHERE sync_status = :status')
  Future<int?> countByStatus(String status);
}

@dao
abstract class SymptomDao {
  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> put(SymptomEntity row);

  @Query(
      'SELECT * FROM symptoms WHERE patient_id = :patientId AND noted_at >= :from AND noted_at < :to ORDER BY noted_at ASC')
  Future<List<SymptomEntity>> between(String patientId, int from, int to);

  @Query(
      'SELECT * FROM symptoms WHERE sync_status != :synced ORDER BY created_at ASC LIMIT :limit')
  Future<List<SymptomEntity>> unsynced(String synced, int limit);

  @Query(
      'SELECT * FROM symptoms WHERE sync_status != :synced AND patient_id = :patientId ORDER BY created_at ASC LIMIT :limit')
  Future<List<SymptomEntity>> unsyncedFor(String synced, String patientId, int limit);

  @Query('UPDATE symptoms SET sync_status = :status WHERE id IN (:ids)')
  Future<void> setStatus(String status, List<String> ids);

  @Query(
      'UPDATE symptoms SET sync_status = :to WHERE sync_status = :from AND patient_id = :patientId')
  Future<void> resetStatus(String from, String to, String patientId);

  @Query(
      'SELECT COUNT(*) FROM symptoms WHERE sync_status = :synced AND noted_at < :before')
  Future<int?> countPurgeable(String synced, int before);

  @Query(
      'DELETE FROM symptoms WHERE sync_status = :synced AND noted_at < :before')
  Future<void> purgeSynced(String synced, int before);

  @Query('SELECT COUNT(*) FROM symptoms')
  Future<int?> countAll();

  @Query('SELECT COUNT(*) FROM symptoms WHERE sync_status = :status')
  Future<int?> countByStatus(String status);
}

@dao
abstract class SecretaryDao {
  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> putPatient(SecPatientEntity row);

  @Query('SELECT * FROM sec_patients WHERE user_id = :userId ORDER BY created_at ASC')
  Future<List<SecPatientEntity>> patients(String userId);

  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> putRequest(SecRequestEntity row);

  @Query('SELECT * FROM sec_requests WHERE user_id = :userId ORDER BY created_at ASC')
  Future<List<SecRequestEntity>> requests(String userId);

  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> putAlert(SecAlertEntity row);

  @Query('SELECT * FROM sec_alerts WHERE user_id = :userId ORDER BY created_at ASC')
  Future<List<SecAlertEntity>> alerts(String userId);
}

@dao
abstract class SyncOpDao {
  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> put(SyncOpEntity row);

  @Query(
      'SELECT * FROM sync_queue WHERE user_id = :userId AND next_retry_at <= :now ORDER BY created_at ASC LIMIT :limit')
  Future<List<SyncOpEntity>> due(String userId, int now, int limit);

  @Query('DELETE FROM sync_queue WHERE id = :id')
  Future<void> done(String id);

  @Query(
      'UPDATE sync_queue SET attempts = attempts + 1, last_error = :error, next_retry_at = :next WHERE id = :id')
  Future<void> fail(String id, String error, int next);

  @Query('SELECT COUNT(*) FROM sync_queue WHERE user_id = :userId')
  Future<int?> count(String userId);

  /// Toutes les opérations d'un genre donné, encore en file (pas encore
  /// confirmées par le serveur). Sert à superposer les modifications locales
  /// pas encore synchronisées sur une liste relue depuis le serveur/cache.
  @Query(
      'SELECT * FROM sync_queue WHERE user_id = :userId AND kind = :kind ORDER BY created_at ASC')
  Future<List<SyncOpEntity>> allOfKind(String userId, String kind);
}

@dao
abstract class CacheDao {
  @Insert(onConflict: OnConflictStrategy.replace)
  Future<void> put(CacheEntryEntity row);

  @Query('SELECT * FROM cache_entries WHERE id = :id')
  Future<CacheEntryEntity?> get(String id);
}
