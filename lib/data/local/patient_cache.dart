import 'dart:convert';

import '../models.dart';

/// Conversion JSON de la liste de patients du médecin, pour le cache local
/// (consultation hors ligne limitée).

Map<String, Object?> patientToJson(Patient p) => {
      'id': p.id,
      'code': p.code,
      'name': p.name,
      'age': p.age,
      'sex': p.sex,
      'conditions': p.conditions,
      'status': p.status.name,
      'lastBpm': p.lastBpm,
      'lastAt': p.lastAt?.millisecondsSinceEpoch,
      'low': p.thresholds.low,
      'high': p.thresholds.high,
      'minDurationS': p.thresholds.minDurationS,
    };

Patient patientFromJson(Map<String, Object?> j) => Patient(
      id: j['id'] as String,
      code: j['code'] as String,
      name: j['name'] as String,
      age: j['age'] as int,
      sex: j['sex'] as String,
      conditions: List<String>.from(j['conditions'] as List),
      status: Severity.values.asNameMap()[j['status']] ?? Severity.normal,
      lastBpm: j['lastBpm'] as int?,
      lastAt: j['lastAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(j['lastAt'] as int),
      thresholds: Thresholds(
          low: j['low'] as int,
          high: j['high'] as int,
          minDurationS: j['minDurationS'] as int),
    );

String encodePatients(List<Patient> list) =>
    jsonEncode([for (final p in list) patientToJson(p)]);

List<Patient> decodePatients(String json) => [
      for (final e in jsonDecode(json) as List)
        patientFromJson(Map<String, Object?>.from(e as Map)),
    ];
