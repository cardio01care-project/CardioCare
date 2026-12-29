import 'dart:collection';

enum Role { patient, doctor, secretary }
enum Severity { normal, attention, critical }
enum AlertStatus { sent, seen, inProgress, handled }
enum LinkStatus { none, pending, accepted }

class Thresholds {
  final int low, high, minDurationS;
  const Thresholds({this.low = 50, this.high = 120, this.minDurationS = 30});
  Thresholds copyWith({int? low, int? high, int? minDurationS}) => Thresholds(
      low: low ?? this.low, high: high ?? this.high, minDurationS: minDurationS ?? this.minDurationS);
}

Severity severityOfBpm(int bpm, Thresholds t) {
  if (bpm < t.low || bpm > t.high) return Severity.critical;
  if (bpm < t.low + 8 || bpm > t.high - 8) return Severity.attention;
  return Severity.normal;
}

String alertTypeLabel(String t) => switch (t) {
      'bradycardia' => 'Bradycardie',
      'tachycardia' => 'Tachycardie',
      'signal_lost' => 'Signal perdu',
      'sos' => 'SOS manuel',
      _ => t,
    };

String alertStatusLabel(AlertStatus s) => switch (s) {
      AlertStatus.sent => 'Envoyée',
      AlertStatus.seen => 'Vue',
      AlertStatus.inProgress => 'En cours',
      AlertStatus.handled => 'Traitée',
    };

class UserProfile {
  final String id, name;
  final Role role;
  final int? age;
  final String? sex, specialty;
  final List<String> conditions;
  const UserProfile({required this.id, required this.name, required this.role, this.age, this.sex, this.specialty, this.conditions = const []});
}

class DoctorLink {
  final LinkStatus status;
  final String? doctorName, specialty;
  const DoctorLink(this.status, {this.doctorName, this.specialty});
}

class Patient {
  final String id, code, name;
  final String? phone;
  final int? age;
  final String sex;
  final List<String> conditions;
  final Severity? status;
  final int? lastBpm;
  final DateTime? lastAt;
  final Thresholds? configuredThresholds;
  Thresholds get thresholds => configuredThresholds ?? (throw StateError('Non disponible'));
  const Patient({required this.id, required this.code, required this.name, required this.age, required this.sex, this.phone,
      this.conditions = const [], this.status = Severity.normal, this.lastBpm, this.lastAt, Thresholds? thresholds = const Thresholds()}) : configuredThresholds = thresholds;
  Patient copyWith({Thresholds? thresholds}) => Patient(id: id, code: code, name: name, age: age, sex: sex, phone: phone,
      conditions: conditions, status: status, lastBpm: lastBpm, lastAt: lastAt, thresholds: thresholds ?? configuredThresholds);
}

class AlertItem {
  final String id, patientId, patientName, type;
  final Severity severity;
  final int? bpm;
  final int durationS;
  final DateTime at;
  final AlertStatus status;
  final String? deliveryLabel;
  final String? note, position;
  final bool? simulated;
  final int? syncRevision;
  Provenance get source => simulated == null ? Provenance.unknown :
      simulated! ? Provenance.simulated : Provenance.real;
  const AlertItem({required this.id, required this.patientId, required this.patientName, required this.type,
      required this.severity, this.bpm, required this.durationS, required this.at, this.status = AlertStatus.sent,
      this.deliveryLabel, this.note, this.position, this.simulated,
      this.syncRevision});
  AlertItem copyWith({AlertStatus? status, String? note}) => AlertItem(id: id, patientId: patientId, patientName: patientName,
      type: type, severity: severity, bpm: bpm, durationS: durationS, at: at, status: status ?? this.status,
      deliveryLabel: deliveryLabel, note: note ?? this.note, position: position,
      simulated: simulated, syncRevision: syncRevision);
}

enum Provenance {
  real('Réelle'), simulated('Simulation'), unknown('Source inconnue');
  const Provenance(this.label);
  final String label;
}

class Reading {
  final DateTime at;
  final int bpm;
  final Provenance source;
  const Reading(this.at, this.bpm, [this.source = Provenance.unknown]);
}

class PartialHistory extends UnmodifiableListView<Reading> {
  final DateTime from, to;
  PartialHistory(List<Reading> rows,this.from,this.to) : super(rows);
}

class SymptomEntry {
  final DateTime at;
  final List<String> symptoms;
  final String comment;
  final String? alertId;
  const SymptomEntry(this.at, this.symptoms, this.comment, {this.alertId});
}

class DashboardStats {
  final int patients, toTreat;
  final int? attention;
  const DashboardStats(this.patients, this.toTreat, this.attention);
}
