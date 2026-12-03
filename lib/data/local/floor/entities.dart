import 'package:floor_community/floor.dart';

/// Entités Floor : une classe par table SQLite locale.
///
/// Les noms de tables et de colonnes des trois premières sont EXACTEMENT ceux
/// de la base créée auparavant avec sqflite (`cardiocare_local.db`, version
/// 1) : les données déjà présentes sur le téléphone sont donc réutilisées
/// telles quelles. Les nouvelles tables (version 2) sont créées par la
/// migration 1 → 2 (voir `floor_local_store.dart`).
/// Toutes les dates sont en millisecondes UTC (INTEGER).
///
/// Pas de clés étrangères : les patients, médecins et alertes d'autres
/// comptes ne sont pas des lignes locales, une contrainte les rejetterait.
/// L'isolation est assurée par `patient_id` / `user_id` dans chaque requête.

@Entity(tableName: 'measurements')
class MeasurementEntity {
  MeasurementEntity(
    this.id,
    this.patientId,
    this.bpm,
    this.simulated,
    this.measuredAt,
    this.createdAt,
    this.updatedAt,
    this.syncStatus,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'patient_id')
  final String patientId;

  final int bpm;
  final int simulated;

  @ColumnInfo(name: 'measured_at')
  final int measuredAt;

  @ColumnInfo(name: 'created_at')
  final int createdAt;

  @ColumnInfo(name: 'updated_at')
  final int updatedAt;

  @ColumnInfo(name: 'sync_status')
  final String syncStatus;
}

@Entity(tableName: 'alerts')
class AlertEntity {
  AlertEntity(
    this.id,
    this.patientId,
    this.patientName,
    this.type,
    this.severity,
    this.bpm,
    this.durationS,
    this.rule,
    this.low,
    this.high,
    this.status,
    this.note,
    this.position,
    this.simulated,
    this.occurredAt,
    this.createdAt,
    this.updatedAt,
    this.syncStatus,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'patient_id')
  final String patientId;

  @ColumnInfo(name: 'patient_name')
  final String patientName;

  final String type;
  final String severity;
  final int? bpm;

  @ColumnInfo(name: 'duration_s')
  final int durationS;

  final String? rule;
  final int? low;
  final int? high;
  final String status;
  final String? note;
  final String? position;
  final int simulated;

  @ColumnInfo(name: 'occurred_at')
  final int occurredAt;

  @ColumnInfo(name: 'created_at')
  final int createdAt;

  @ColumnInfo(name: 'updated_at')
  final int updatedAt;

  @ColumnInfo(name: 'sync_status')
  final String syncStatus;
}

@Entity(tableName: 'symptoms')
class SymptomEntity {
  SymptomEntity(
    this.id,
    this.patientId,
    this.symptoms,
    this.comment,
    this.alertId,
    this.notedAt,
    this.createdAt,
    this.updatedAt,
    this.syncStatus,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'patient_id')
  final String patientId;

  /// Liste de symptômes encodée en JSON.
  final String symptoms;

  final String comment;

  @ColumnInfo(name: 'alert_id')
  final String? alertId;

  @ColumnInfo(name: 'noted_at')
  final int notedAt;

  @ColumnInfo(name: 'created_at')
  final int createdAt;

  @ColumnInfo(name: 'updated_at')
  final int updatedAt;

  @ColumnInfo(name: 'sync_status')
  final String syncStatus;
}

// ------------------------------------------------------------ secrétaire

/// Patient connu de la secrétaire (aucune donnée médicale). Le mot de passe
/// n'est JAMAIS stocké ici.
@Entity(tableName: 'sec_patients')
class SecPatientEntity {
  SecPatientEntity(
    this.id,
    this.userId,
    this.name,
    this.contact,
    this.doctor,
    this.state,
    this.age,
    this.sex,
    this.conditions,
    this.code,
    this.codeExpiresAt,
    this.createdAt,
    this.updatedAt,
    this.syncStatus,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'user_id')
  final String userId;

  final String name;
  final String contact;
  final String doctor;
  final String state;
  final int? age;
  final String? sex;

  /// Liste encodée en JSON.
  final String conditions;

  final String? code;

  @ColumnInfo(name: 'code_expires_at')
  final int? codeExpiresAt;

  @ColumnInfo(name: 'created_at')
  final int createdAt;

  @ColumnInfo(name: 'updated_at')
  final int updatedAt;

  @ColumnInfo(name: 'sync_status')
  final String syncStatus;
}

@Entity(tableName: 'sec_requests')
class SecRequestEntity {
  SecRequestEntity(
    this.id,
    this.userId,
    this.patientName,
    this.doctor,
    this.requestedAt,
    this.state,
    this.createdAt,
    this.updatedAt,
    this.syncStatus,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'user_id')
  final String userId;

  @ColumnInfo(name: 'patient_name')
  final String patientName;

  final String doctor;

  @ColumnInfo(name: 'requested_at')
  final int requestedAt;

  final String state;

  @ColumnInfo(name: 'created_at')
  final int createdAt;

  @ColumnInfo(name: 'updated_at')
  final int updatedAt;

  @ColumnInfo(name: 'sync_status')
  final String syncStatus;
}

@Entity(tableName: 'sec_alerts')
class SecAlertEntity {
  SecAlertEntity(
    this.id,
    this.userId,
    this.patientName,
    this.title,
    this.critical,
    this.occurredAt,
    this.followUp,
    this.createdAt,
    this.updatedAt,
    this.syncStatus,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'user_id')
  final String userId;

  @ColumnInfo(name: 'patient_name')
  final String patientName;

  final String title;
  final int critical;

  @ColumnInfo(name: 'occurred_at')
  final int occurredAt;

  @ColumnInfo(name: 'follow_up')
  final String followUp;

  @ColumnInfo(name: 'created_at')
  final int createdAt;

  @ColumnInfo(name: 'updated_at')
  final int updatedAt;

  @ColumnInfo(name: 'sync_status')
  final String syncStatus;
}

// -------------------------------------------- file d'opérations et cache

/// Opération locale en attente d'envoi au serveur (ex. : « demande acceptée »).
/// Jamais supprimée tant que le serveur ne l'a pas confirmée.
@Entity(tableName: 'sync_queue')
class SyncOpEntity {
  SyncOpEntity(
    this.id,
    this.userId,
    this.kind,
    this.payload,
    this.attempts,
    this.lastError,
    this.nextRetryAt,
    this.createdAt,
  );

  @primaryKey
  final String id;

  @ColumnInfo(name: 'user_id')
  final String userId;

  final String kind;

  /// Contenu JSON de l'opération (jamais de mot de passe).
  final String payload;

  final int attempts;

  @ColumnInfo(name: 'last_error')
  final String? lastError;

  @ColumnInfo(name: 'next_retry_at')
  final int nextRetryAt;

  @ColumnInfo(name: 'created_at')
  final int createdAt;
}

/// Cache léger par compte (liste de patients du médecin, date de dernière
/// synchronisation…). L'identifiant est « userId|clé ».
@Entity(tableName: 'cache_entries')
class CacheEntryEntity {
  CacheEntryEntity(this.id, this.userId, this.content, this.cachedAt);

  @primaryKey
  final String id;

  @ColumnInfo(name: 'user_id')
  final String userId;

  final String content;

  @ColumnInfo(name: 'cached_at')
  final int cachedAt;
}
