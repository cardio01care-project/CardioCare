
import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/analysis_engine.dart';
import 'api.dart';
import 'local/authorized_reads.dart';
import 'models.dart';

class DoctorAlertSnapshot {
  DoctorAlertSnapshot(this.patientIds, List<AlertItem> rows) {
    final unique = <String, AlertItem>{};
    for (final alert in rows) {
      if (!patientIds.contains(alert.patientId)) continue;
      final previous = unique[alert.id];
      if (previous == null ||
          (alert.syncRevision ?? 0) >= (previous.syncRevision ?? 0)) {
        unique[alert.id] = alert;
      }
    }
    alerts = unique.values.toList()..sort((a, b) => b.at.compareTo(a.at));
  }

  final Set<String> patientIds;
  late final List<AlertItem> alerts;
  DashboardStats get stats => DashboardStats(patientIds.length,
      alerts.where((a) => a.status != AlertStatus.handled).length, null);
}

// Supabase Realtime accepts at most 100 values per IN filter.
Iterable<List<String>> alertPatientGroups(Iterable<String> ids) sync* {
  const limit = 100;
  for (var i = 0; i < ids.length; i += limit) {
    yield ids.skip(i).take(limit).toList();
  }
}

/// Authorized reads and doctor alert edits. The patient journal stays in LocalFirstApi.
class SupabaseApi implements CardioApi {
  SupabaseApi(this.client, this.access);
  final SupabaseClient client;
  final AuthorizedReads access;

  @override
  Stream<void> get changes => _updates.stream;
  final _updates = StreamController<void>.broadcast();
  Set<String>? _lastRoster;
  void dispose() => _updates.close();

  Future<Object> _rpc(String name) async =>
      (await client.rpc(name).timeout(const Duration(seconds: 15))) as Object;

  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

  Future<Map<String, Patient>> _roster() async {
    access.check(Role.doctor);
    final rows =
        await access.read('roster', () => _rpc('cardio_doctor_patients'));
    final result = <String, Patient>{};
    for (final row in rows as List) {
      final id = row['patient_id'] as String;
      if (!_uuid.hasMatch(id) || result.containsKey(id))
        throw const FormatException();
      result[id] = Patient(
          id: id,
          name: row['name'] as String? ?? 'Nom non disponible',
          age: row['age'] as int?,
          sex: row['sex'] as String? ?? 'Non renseigné',
          phone: row['phone'] as String?,
          conditions: [if (row['conditions'] case final String text) text],
          code: 'Non disponible',
          thresholds: null,
          status: null);
    }
    access.check(Role.doctor);
    final previous = _lastRoster;
    _lastRoster = result.keys.toSet();
    if (previous != null &&
        previous.any((id) => !result.containsKey(id)) &&
        !_updates.isClosed) {
      _updates.add(null);
    }
    return result;
  }

  @override
  Future<List<Patient>> patients() =>
      access.transaction(() async => (await _roster()).values.toList());

  @override
  Future<Patient> patient(String id) => access.transaction(
      () async => (await _roster())[id] ?? (throw const Unavailable()));

  @override
  Future<DoctorLink> myLink() => access.transaction(() async {
        access.check(Role.patient);
        final rows = await access.read(
            'doctor:${access.user}', () => _rpc('cardio_my_doctor')) as List;
        if (rows.isEmpty) {
          final pending = await access.read('association:${access.user}',
              () => _rpc('cardio_patient_association_pending'));
          return DoctorLink(pending == true ? LinkStatus.pending : LinkStatus.none);
        }
        return DoctorLink(LinkStatus.accepted,
            doctorName: rows.single['name'] as String? ?? 'Nom non disponible');
      });

  Future<List<dynamic>> _pages(String table, String columns, List<String> ids,
      {DateTime? from, DateTime? to}) async {
    final rows = <dynamic>[];
    final seen = <String>{};
    int? expected;
    while (true) {
      access.check(Role.doctor);
      var query = client.from(table).select(columns);
      query = ids.length == 1
          ? query.eq('patient_id', ids.single)
          : query.inFilter('patient_id', ids);
      if (from != null && to != null) {
        query = query
            .gte('measured_at', from.toUtc().toIso8601String())
            .lt('measured_at', to.toUtc().toIso8601String());
      }
      final response = await access.guarded(() => query
          .order('id', ascending: true)
          .range(rows.length, rows.length + 499)
          .count(CountOption.exact)
          .timeout(const Duration(seconds: 15)));
      final page = response.data;
      expected ??= response.count;
      if (response.count != expected ||
          page.any((row) => !seen.add(row['id'] as String))) {
        throw const FormatException('Résultat incohérent');
      }
      rows.addAll(page);
      if (rows.length == expected) return rows;
      if (page.isEmpty || rows.length > expected) throw const FormatException();
    }
  }

  Future<void> _confirm(Iterable<String> ids) async {
    if (access.offline()) return;
    final live = await _roster();
    if (!ids.every(live.containsKey)) throw const Unavailable();
  }

  @override
  Future<List<Reading>> readings(
          String patientId, DateTime from, DateTime to) =>
      access.transaction(() async {
        if (!(await _roster()).containsKey(patientId) || !from.isBefore(to)) {
          throw const Unavailable();
        }
        final snapshot = await access.read(
            'measurements:$patientId',
            () async => {
                  'from': from.millisecondsSinceEpoch,
                  'to': to.millisecondsSinceEpoch,
                  'rows': await _pages('measurements',
                      'id,patient_id,bpm,measured_at,simulated', [patientId],
                      from: from, to: to)
                }) as Map;
        final start = snapshot['from'] as int, end = snapshot['to'] as int;
        if (end <= from.millisecondsSinceEpoch ||
            start >= to.millisecondsSinceEpoch) {
          throw const Unavailable();
        }
        final readings = <Reading>[];
        for (final row in snapshot['rows'] as List) {
          if (row['patient_id'] != patientId) throw const FormatException();
          final at = DateTime.parse(row['measured_at'] as String).toLocal();
          if (at.isBefore(from) || !at.isBefore(to)) continue;
          readings.add(Reading(
              at,
              row['bpm'] as int,
              row['simulated'] == true
                  ? Provenance.simulated
                  : Provenance.unknown));
        }
        await _confirm([patientId]);
        readings.sort((a, b) => a.at.compareTo(b.at));
        if (from.millisecondsSinceEpoch < start ||
            to.millisecondsSinceEpoch > end) {
          return PartialHistory(
              readings,
              from.millisecondsSinceEpoch < start
                  ? DateTime.fromMillisecondsSinceEpoch(start)
                  : from,
              to.millisecondsSinceEpoch > end
                  ? DateTime.fromMillisecondsSinceEpoch(end)
                  : to);
        }
        return readings;
      });

  Future<Map<String, List<dynamic>>> _alertRows(List<String> group) async {
    final rows = await _pages(
        'alerts',
        'id,patient_id,type,severity,bpm,duration_s,occurred_at,status,note,position,simulated,sync_revision',
        group);
    final byPatient = {for (final id in group) id: <dynamic>[]};
    for (final row in rows) {
      final target = byPatient[row['patient_id']];
      if (target == null) throw const FormatException();
      target.add(row);
    }
    return byPatient;
  }

  Future<DoctorAlertSnapshot> _alerts(
      Map<String, Patient> roster, String? patientId) async {
    if (patientId != null && !roster.containsKey(patientId)) {
      throw const Unavailable();
    }
    final ids = patientId == null ? roster.keys : [patientId];
    final results = <AlertItem>[];
    // One request per group, loaded lazily so offline reads stay local.
    // Preserve separate cache slots for revision-checked doctor edits.
    final byPatient = <String, List<dynamic>>{};
    for (final group in alertPatientGroups(ids)) {
      late final batch = _alertRows(group);
      for (final id in group) {
        byPatient[id] = await access.read(
            'alerts:$id', () async => (await batch)[id]!) as List;
      }
    }
    for (final id in ids) {
      final rows = byPatient[id]!;
      for (final row in rows) {
        if (row['patient_id'] != id) throw const FormatException();
        results.add(AlertItem(
            id: row['id'] as String,
            patientId: id,
            patientName: roster[id]!.name,
            type: row['type'] as String,
            severity: Severity.values.byName(row['severity'] as String),
            bpm: row['bpm'] as int?,
            durationS: row['duration_s'] as int,
            at: DateTime.parse(row['occurred_at'] as String).toLocal(),
            status: AlertStatus.values.byName(row['status'] as String),
            note: row['note'] as String?,
            syncRevision: row['sync_revision'] as int?,
            position: row['position'] as String?,
            simulated: row['simulated'] == true ? true : null));
      }
    }
    await _confirm(ids);
    return DoctorAlertSnapshot(roster.keys.toSet(), results);
  }

  @override
  Future<List<AlertItem>> alerts(
          {String? patientId, Severity? severity, AlertStatus? status}) =>
      access.transaction(() async {
        final data = await _alerts(await _roster(), patientId);
        return data.alerts
            .where((a) =>
                (severity == null || a.severity == severity) &&
                (status == null || a.status == status))
            .toList();
      });

  bool get canWatchDoctorAlerts => access.current() && !access.offline() &&
      access.role == Role.doctor && client.auth.currentUser?.id == access.user;

  Future<DoctorAlertSnapshot> doctorAlerts() =>
      access.transaction(() async => _alerts(await _roster(), null));

  @override
  Future<DashboardStats> dashboard() async => (await doctorAlerts()).stats;

  @override
  Future<Thresholds> myThresholds() async => throw const Unavailable();
  @override
  Future<Patient> acceptPatientCode(String code) async =>
      throw const Unavailable();
  @override
  Future<void> setThresholds(String patientId, Thresholds t) async =>
      throw const Unavailable();
  @override
  Future<void> updateAlert(String id,
          {AlertStatus? status, String? note}) async =>
      throw const Unavailable();

  Future<void> editDoctorAlert(AlertItem alert,
      {AlertStatus? status, bool setNote = false, String? note}) async {
    access.check(Role.doctor);
    final revision = alert.syncRevision;
    if (revision == null || revision < 1 ||
        (status == null && !setNote) || status == AlertStatus.sent ||
        (!setNote && note != null)) {
      throw const Unavailable();
    }
    await access.editDoctorAlert(alert, () async {
      final response = await client.rpc('cardio_doctor_update_alert', params: {
        'p_alert_id': alert.id,
        'p_expected_revision': revision,
        'p_expected_permissions_version': access.version,
        'p_status': status?.name,
        'p_set_note': setNote,
        'p_note': note,
      }).timeout(const Duration(seconds: 15));
      if (response is! List || response.length != 1) {
        throw const FormatException();
      }
      final row = response.single as Map<String, dynamic>;
      final confirmedRevision = row['sync_revision'];
      if (row['id'] != alert.id ||
          row['status'] != (status ?? alert.status).name ||
          !row.containsKey('note') ||
          row['note'] != (setNote ? note : alert.note) ||
          confirmedRevision is! int || confirmedRevision <= revision) {
        throw const FormatException();
      }
      return row;
    });
    if (!_updates.isClosed) _updates.add(null);
  }

  @override
  Future<void> pushMeasurement(int bpm, bool simulated,
          {String? id, DateTime? measuredAt}) async =>
      throw const Unavailable();
  @override
  Future<void> sendAlert(AlertDraft draft,
          {required bool simulated, String? id}) async =>
      throw const Unavailable();
  @override
  Future<void> addSymptoms(List<String> symptoms, String comment,
          {String? alertId}) async =>
      throw const Unavailable();
  @override
  Future<List<SymptomEntry>> symptoms() async => throw const Unavailable();
}
