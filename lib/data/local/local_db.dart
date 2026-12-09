import 'local_store.dart';

/// Tables locales de l'espace secrétaire.
enum SecTable {
  patients('sec_patients'),
  requests('sec_requests'),
  alerts('sec_alerts');

  const SecTable(this.sqlName);
  final String sqlName;
}

/// Base locale complète de CardioCare (SQLite via Floor sur le téléphone,
/// mémoire sur le web et dans les tests).
///
/// [LocalStore] : données du patient (mesures, alertes, symptômes).
/// En plus : données de la secrétaire, file des opérations à synchroniser,
/// et cache léger (médecin, dates de synchronisation).
///
/// Toutes les données sont rattachées à un `user_id` / `patient_id` : un
/// compte ne lit jamais les lignes d'un autre compte du même téléphone.
abstract class LocalDb implements LocalStore {
  // ----------------------------------------------------------- secrétaire
  Future<List<Map<String, Object?>>> secList(SecTable table, String userId);
  Future<void> secPut(SecTable table, Map<String, Object?> row);

  // ------------------------------------------- file d'opérations (sync)
  /// Ajoute une opération (`id`, `user_id`, `kind`, `payload` JSON, …).
  Future<void> queuePut(Map<String, Object?> op);

  /// Opérations de [userId] dont l'heure de nouvel essai est passée.
  Future<List<Map<String, Object?>>> queueDue(String userId,
      {required int nowMs, int limit = 50});

  /// Opération confirmée par le serveur : retirée de la file.
  Future<void> queueDone(String id);

  /// Échec : on garde l'opération, on note l'erreur et le prochain essai.
  Future<void> queueFail(String id,
      {required String error, required int nextRetryMs});

  Future<int> queueCount(String userId);

  /// Toutes les opérations d'un genre (`kind`) encore en file pour ce compte,
  /// confirmées ou non. Sert à superposer une modification locale pas encore
  /// synchronisée sur une liste relue depuis le serveur ou le cache (ex. :
  /// statut d'alerte changé par le médecin pendant une coupure réseau).
  Future<List<Map<String, Object?>>> queueAllOfKind(
      String userId, String kind);

  // --------------------------------------------------------------- cache
  Future<void> cachePut(String userId, String key, String json, int atMs);

  /// (contenu, date en ms) ou null.
  Future<(String, int)?> cacheGet(String userId, String key);

  // ---------------------------------------------------------- reprise sync
  /// Après une interruption : les lignes `syncing` de ce compte repassent à
  /// `pending` (leur envoi n'a pas été confirmé).
  Future<void> resetSyncing(String patientId);
}
