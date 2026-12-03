import 'entities.dart';

/// Conversions entre les lignes (`Map`) de [LocalStore] et les entités Floor.
/// Gardées hors des entités pour que le générateur Floor ne voie qu'un seul
/// constructeur par classe.

MeasurementEntity measurementEntityFromMap(Map<String, Object?> m) => MeasurementEntity(
        m['id'] as String,
        m['patient_id'] as String,
        m['bpm'] as int,
        (m['simulated'] as int?) ?? 0,
        m['measured_at'] as int,
        m['created_at'] as int,
        m['updated_at'] as int,
        (m['sync_status'] as String?) ?? 'pending',
    );

extension MeasurementEntityMap on MeasurementEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'patient_id': patientId,
        'bpm': bpm,
        'simulated': simulated,
        'measured_at': measuredAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      };
}

AlertEntity alertEntityFromMap(Map<String, Object?> m) => AlertEntity(
        m['id'] as String,
        m['patient_id'] as String,
        (m['patient_name'] as String?) ?? '',
        m['type'] as String,
        m['severity'] as String,
        m['bpm'] as int?,
        (m['duration_s'] as int?) ?? 0,
        m['rule'] as String?,
        m['low'] as int?,
        m['high'] as int?,
        (m['status'] as String?) ?? 'sent',
        m['note'] as String?,
        m['position'] as String?,
        (m['simulated'] as int?) ?? 0,
        m['occurred_at'] as int,
        m['created_at'] as int,
        m['updated_at'] as int,
        (m['sync_status'] as String?) ?? 'pending',
    );

extension AlertEntityMap on AlertEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'patient_id': patientId,
        'patient_name': patientName,
        'type': type,
        'severity': severity,
        'bpm': bpm,
        'duration_s': durationS,
        'rule': rule,
        'low': low,
        'high': high,
        'status': status,
        'note': note,
        'position': position,
        'simulated': simulated,
        'occurred_at': occurredAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      };
}

SymptomEntity symptomEntityFromMap(Map<String, Object?> m) => SymptomEntity(
        m['id'] as String,
        m['patient_id'] as String,
        m['symptoms'] as String,
        (m['comment'] as String?) ?? '',
        m['alert_id'] as String?,
        m['noted_at'] as int,
        m['created_at'] as int,
        m['updated_at'] as int,
        (m['sync_status'] as String?) ?? 'pending',
    );

extension SymptomEntityMap on SymptomEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'patient_id': patientId,
        'symptoms': symptoms,
        'comment': comment,
        'alert_id': alertId,
        'noted_at': notedAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      };
}

// ------------------------------------------------------------ secrétaire

SecPatientEntity secPatientEntityFromMap(Map<String, Object?> m) =>
    SecPatientEntity(
      m['id'] as String,
      m['user_id'] as String,
      m['name'] as String,
      (m['contact'] as String?) ?? '',
      (m['doctor'] as String?) ?? '',
      m['state'] as String,
      m['age'] as int?,
      m['sex'] as String?,
      (m['conditions'] as String?) ?? '[]',
      m['code'] as String?,
      m['code_expires_at'] as int?,
      m['created_at'] as int,
      m['updated_at'] as int,
      (m['sync_status'] as String?) ?? 'pending',
    );

extension SecPatientEntityMap on SecPatientEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'user_id': userId,
        'name': name,
        'contact': contact,
        'doctor': doctor,
        'state': state,
        'age': age,
        'sex': sex,
        'conditions': conditions,
        'code': code,
        'code_expires_at': codeExpiresAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      };
}

SecRequestEntity secRequestEntityFromMap(Map<String, Object?> m) =>
    SecRequestEntity(
      m['id'] as String,
      m['user_id'] as String,
      m['patient_name'] as String,
      (m['doctor'] as String?) ?? '',
      m['requested_at'] as int,
      m['state'] as String,
      m['created_at'] as int,
      m['updated_at'] as int,
      (m['sync_status'] as String?) ?? 'pending',
    );

extension SecRequestEntityMap on SecRequestEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'user_id': userId,
        'patient_name': patientName,
        'doctor': doctor,
        'requested_at': requestedAt,
        'state': state,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      };
}

SecAlertEntity secAlertEntityFromMap(Map<String, Object?> m) => SecAlertEntity(
      m['id'] as String,
      m['user_id'] as String,
      m['patient_name'] as String,
      m['title'] as String,
      (m['critical'] as int?) ?? 0,
      m['occurred_at'] as int,
      m['follow_up'] as String,
      m['created_at'] as int,
      m['updated_at'] as int,
      (m['sync_status'] as String?) ?? 'pending',
    );

extension SecAlertEntityMap on SecAlertEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'user_id': userId,
        'patient_name': patientName,
        'title': title,
        'critical': critical,
        'occurred_at': occurredAt,
        'follow_up': followUp,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      };
}

// ---------------------------------------------------------- file d'opérations

SyncOpEntity syncOpEntityFromMap(Map<String, Object?> m) => SyncOpEntity(
      m['id'] as String,
      m['user_id'] as String,
      m['kind'] as String,
      m['payload'] as String,
      (m['attempts'] as int?) ?? 0,
      m['last_error'] as String?,
      (m['next_retry_at'] as int?) ?? 0,
      m['created_at'] as int,
    );

extension SyncOpEntityMap on SyncOpEntity {
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'user_id': userId,
        'kind': kind,
        'payload': payload,
        'attempts': attempts,
        'last_error': lastError,
        'next_retry_at': nextRetryAt,
        'created_at': createdAt,
      };
}
