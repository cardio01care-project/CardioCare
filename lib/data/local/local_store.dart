/// État de synchronisation d'une ligne stockée en local.
///
/// - [pending] : créée sur le téléphone, pas encore confirmée par le serveur.
/// - [synced]  : confirmée par le serveur (la copie locale sert de cache).
/// - [syncing] : envoi en cours (remise à [pending] si l'appli est interrompue).
/// - [failed]  : un envoi a échoué ; elle sera réessayée (jamais supprimée).
/// - [quarantined] : conservée localement, incompatible avec le serveur.
enum SyncStatus { pending, syncing, synced, failed, quarantined }

/// Contrat measurements.bpm de 202612030001_sync_tables.sql.
/// Ne détermine jamais le déclenchement des alertes médicales.
bool canUploadBpm(Object? bpm) => bpm is int && bpm >= 20 && bpm <= 300;

/// Tables locales.
///
/// Les noms de tables et de colonnes sont volontairement ceux prévus pour
/// Supabase, afin que la synchronisation reste simple à brancher plus tard.
/// Toutes les dates sont stockées en millisecondes UTC (INTEGER).
enum LocalTable {
  measurements('measurements', 'measured_at'),
  alerts('alerts', 'occurred_at'),
  symptoms('symptoms', 'noted_at');

  const LocalTable(this.sqlName, this.timeColumn);

  /// Nom de la table SQL.
  final String sqlName;

  /// Colonne qui contient la date « métier » de la ligne.
  final String timeColumn;
}

/// Accès bas niveau à la base locale. L'interface ne connaît ni Flutter ni
/// l'interface graphique : elle est implémentée par SQLite (téléphone) et par
/// une version en mémoire (démo et tests).
///
/// Chaque ligne est une `Map` dont les clés sont les noms de colonnes. Elle
/// contient toujours `id` (UUID), `patient_id`, `sync_status`, `created_at`
/// et la colonne de date de sa table.
abstract class LocalStore {
  /// Insère la ligne, ou la remplace si l'`id` existe déjà.
  Future<void> put(LocalTable table, Map<String, Object?> row);

  /// Lignes d'un patient dont la date est dans [from, to[ (tri chronologique).
  Future<List<Map<String, Object?>>> between(
    LocalTable table, {
    required String patientId,
    required DateTime from,
    required DateTime to,
  });

  /// Lignes pas encore confirmées par le serveur (`pending`, `syncing` ou
  /// `failed`), les plus anciennes d'abord. Avec [patientId], seulement celles
  /// de ce compte (isolation des comptes : on n'envoie jamais les lignes d'un
  /// autre utilisateur).
  Future<List<Map<String, Object?>>> unsynced(LocalTable table,
      {int limit = 200, String? patientId});

  /// Change le statut de synchronisation de ces lignes.
  Future<void> markStatus(
      LocalTable table, Iterable<String> ids, SyncStatus status);

  /// Marque ces lignes comme confirmées par le serveur.
  Future<void> markSynced(LocalTable table, Iterable<String> ids);

  /// Supprime les lignes déjà synchronisées et plus anciennes que [before].
  /// Les lignes `pending` / `failed` ne sont JAMAIS supprimées.
  Future<int> purgeSynced(LocalTable table, {required DateTime before});

  /// Nombre de lignes (éventuellement filtrées par statut).
  Future<int> count(LocalTable table, {SyncStatus? status});

  Future<void> close();
}
