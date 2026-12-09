import 'dart:convert';

import '../models.dart';

/// Conversion JSON de la liste d'alertes du médecin, pour le cache local
/// (consultation hors ligne, et superposition des modifications pas encore
/// synchronisées — voir `LocalFirstApi.alerts()`).

Map<String, Object?> alertItemToJson(AlertItem a) => {
      'id': a.id,
      'patientId': a.patientId,
      'patientName': a.patientName,
      'type': a.type,
      'severity': a.severity.name,
      'bpm': a.bpm,
      'durationS': a.durationS,
      'at': a.at.millisecondsSinceEpoch,
      'status': a.status.name,
      'note': a.note,
      'position': a.position,
      'simulated': a.simulated,
    };

AlertItem alertItemFromJson(Map<String, Object?> j) => AlertItem(
      id: j['id'] as String,
      patientId: j['patientId'] as String,
      patientName: j['patientName'] as String,
      type: j['type'] as String,
      severity: Severity.values.asNameMap()[j['severity']] ?? Severity.normal,
      bpm: j['bpm'] as int?,
      durationS: j['durationS'] as int,
      at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      status: AlertStatus.values.asNameMap()[j['status']] ?? AlertStatus.sent,
      note: j['note'] as String?,
      position: j['position'] as String?,
      simulated: j['simulated'] as bool? ?? false,
    );

String encodeAlerts(List<AlertItem> list) =>
    jsonEncode([for (final a in list) alertItemToJson(a)]);

List<AlertItem> decodeAlerts(String json) => [
      for (final e in jsonDecode(json) as List)
        alertItemFromJson(Map<String, Object?>.from(e as Map)),
    ];
