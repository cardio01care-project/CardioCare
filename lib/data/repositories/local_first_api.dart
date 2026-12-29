import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../domain/analysis_engine.dart';
import '../api.dart';
import '../supabase_api.dart';
import '../local/local_db.dart';
import '../local/local_store.dart';
import '../sync/sync_service.dart';
import '../models.dart';

/// Dépôt « local d'abord » (Repository) : c'est lui que l'interface utilise
/// via [CardioApi].
///
/// Pour le patient connecté ([ownPatientId]) :
/// - **écriture** : mesures, alertes et symptômes sont enregistrés dans la base
///   locale (SQLite) avec le statut `pending`, avec ou sans Internet ;
/// - **lecture** : l'historique est lu depuis la base locale, les lignes
///   en attente et les lignes déjà synchronisées s'affichent de la même façon.
///
/// Tout le reste (médecin, patients, seuils, lien médecin…) est délégué à
/// [inner].
///
/// L'envoi vers Supabase n'est pas fait ici : il sera assuré par un service de
/// synchronisation séparé, qui lit les lignes `pending` de [store].
class LocalFirstApi implements CardioApi {
  LocalFirstApi({
    required this.inner,
    required this.store,
    this.db,
    this.userId,
    this.ownPatientId,
    this.ownPatientName = '',
    this.retention = const Duration(days: 7),
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? DateTime.now {
    _innerSub = inner.changes.listen((_) => _changes.add(null));
  }

  final SupabaseApi inner;

  void _checkOwner() {
    final access = inner.access;
    access.check(Role.patient);
    if (ownPatientId != access.user || userId != access.user) throw const Unavailable();
  }

  Future<List<Map<String,Object?>>> _ownRows(LocalTable table, String id,
      DateTime from, DateTime to) async {
    _checkOwner();
    final access = inner.access;
    Future<List<Map<String,Object?>>> read() async {
      final rows = await store.between(table,patientId:id,from:from,to:to);
      _checkOwner();
      if (rows.any((r)=> r['patient_id'] != id)) throw const Unavailable();
      return rows;
    }
    return access.transaction(read);
  }
  final LocalStore store;

  /// Base complète (cache du médecin, dates de synchronisation). Facultative :
  /// sans elle, le dépôt fonctionne comme avant.
  final LocalDb? db;

  /// Compte connecté (patient, médecin ou secrétaire) : clé du cache local.
  final String? userId;

  /// Identifiant du patient connecté (null si le compte est un médecin).
  final String? ownPatientId;
  final String ownPatientName;

  /// Durée pendant laquelle les lignes déjà synchronisées restent en local.
  final Duration retention;

  /// Vrai quand une synchronisation vers le serveur est branchée et joignable.
  /// Tant que c'est faux, les alertes restent sur le téléphone (voir l'écran
  /// d'alerte).
  bool serverConnected = false;

  final Uuid _uuid;

  final DateTime Function() _clock;
  final _changes = StreamController<void>.broadcast();
  StreamSubscription<void>? _innerSub;

  @override
  Stream<void> get changes => _changes.stream;

  // Separate from [changes]: measurements arrive every few seconds.
  final _measurementChanges = StreamController<void>.broadcast();
  Stream<void> get measurementChanges => _measurementChanges.stream;

  /// À appeler une fois après la création : nettoyage du cache ancien.
  void start() {
    // Purge suspendue pendant la validation du PULL.
  }

  SyncService? _sync;

  /// Branche la synchronisation vers le serveur. Les écritures locales la
  /// déclenchent ; [serverConnected] suit sa disponibilité.
  void attachSync(SyncService service) {
    _sync = service;
  }

  void notifyAlertSync() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Date de la dernière synchronisation réussie (null si jamais).
  Future<DateTime?> lastSync() async {
    final s = _sync;
    if (s != null) return s.lastSync();
    final d = db, u = userId;
    if (d == null || u == null) return null;
    final c = await d.cacheGet(u, SyncService.lastSyncKey);
    return c == null ? null : DateTime.fromMillisecondsSinceEpoch(c.$2);
  }

  void dispose() {
    _sync?.dispose();
    _innerSub?.cancel();
    inner.dispose();
    _changes.close();
    _measurementChanges.close();
  }

  Future<void> purgeOld() async {
    final before = _clock().subtract(retention);
    for (final table in LocalTable.values) {
      await store.purgeSynced(table, before: before);
    }
  }

  bool _isMine(String? patientId) =>
      ownPatientId != null && patientId == ownPatientId;

  static int _ms(DateTime date) => date.toUtc().millisecondsSinceEpoch;
  static DateTime _dt(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms as int);

  // ---------------------------------------------------------------- écriture

  @override
  Future<void> pushMeasurement(int bpm, bool simulated,
      {String? id, DateTime? measuredAt}) async {
    _checkOwner();
    final patientId = ownPatientId;
    if (patientId == null) return;
    final now = _ms(measuredAt ?? _clock());
    final measurementId = id ?? _uuid.v4();
    await store.put(LocalTable.measurements, {
      'id': measurementId,
      'patient_id': patientId,
      'bpm': bpm,
      'simulated': simulated ? 1 : 0,
      'measured_at': now,
      'created_at': now,
      'updated_at': now,
      'sync_status': canUploadBpm(bpm)
          ? SyncStatus.pending.name
          : SyncStatus.quarantined.name,
    });
    _sync?.trigger();
    if (!simulated) {
      try {
        await inner.access.recordCapture(measurementId, now, bpm);
      } catch (_) {
        // Already collected. Without an authenticated receipt the UI will
        // display unknown provenance. Do not enqueue the measurement again.
      }
    }
    if (!_measurementChanges.isClosed) _measurementChanges.add(null);
  }

  @override
  Future<void> sendAlert(AlertDraft draft,
      {required bool simulated, String? id}) async {
    _checkOwner();
    final patientId = ownPatientId;
    if (patientId == null) {
      return inner.sendAlert(draft, simulated: simulated, id: id);
    }
    final now = _ms(_clock());
    await store.put(LocalTable.alerts, {
      'id': id ?? _uuid.v4(),
      'patient_id': patientId,
      'patient_name': ownPatientName,
      'type': draft.type,
      'severity': draft.severity.name,
      'bpm': draft.bpm,
      'duration_s': draft.durationS,
      'rule': draft.rule,
      'low': draft.low,
      'high': draft.high,
      'status': AlertStatus.sent.name,
      'note': null,
      'position': null,
      'simulated': simulated ? 1 : 0,
      'occurred_at': now,
      'created_at': now,
      'updated_at': now,
      'sync_status': SyncStatus.pending.name,
    });
    _changes.add(null);
    _sync?.trigger();
  }

  @override
  Future<void> addSymptoms(List<String> symptoms, String comment,
      {String? alertId}) async {
    _checkOwner();
    final patientId = ownPatientId;
    if (patientId == null) {
      return inner.addSymptoms(symptoms, comment, alertId: alertId);
    }
    final now = _ms(_clock());
    await store.put(LocalTable.symptoms, {
      'id': _uuid.v4(),
      'patient_id': patientId,
      'symptoms': jsonEncode(symptoms),
      'comment': comment,
      'alert_id': alertId,
      'noted_at': now,
      'created_at': now,
      'updated_at': now,
      'sync_status': SyncStatus.pending.name,
    });
    _changes.add(null);
    _sync?.trigger();
  }

  // ----------------------------------------------------------------- lecture

  @override
  Future<List<Reading>> readings(
      String patientId, DateTime from, DateTime to) async {
    if (!_isMine(patientId)) return inner.readings(patientId, from, to);
    final access = inner.access;
    final rows = await _ownRows(LocalTable.measurements, patientId, from, to);
    final confirmed = await access.confirmedCaptures(rows);
    _checkOwner();
    final all = <Reading>[
      for (final r in rows) Reading(_dt(r['measured_at']), r['bpm'] as int,
          r['simulated'] == 1 ? Provenance.simulated :
          confirmed.contains(r['id']) && r['simulated'] == 0 ? Provenance.real : Provenance.unknown),
    ];
    _checkOwner();
    return all;
  }

  @override
  Future<List<AlertItem>> alerts(
      {String? patientId, Severity? severity, AlertStatus? status}) async {
    if (!_isMine(patientId)) {
      return inner.alerts(patientId: patientId, severity: severity, status: status);
    }
    final rows = await _ownRows(LocalTable.alerts,ownPatientId!,
        DateTime.fromMillisecondsSinceEpoch(0),_clock().add(const Duration(days: 1)));
    final list = <AlertItem>[
      for (final r in rows) _alertFromRow(r),
    ]
        .where((a) =>
            (severity == null || a.severity == severity) &&
            (status == null || a.status == status))
        .toList();
    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  }

  @override
  Future<List<SymptomEntry>> symptoms() async {
    _checkOwner();
    final patientId = ownPatientId;
    if (patientId == null) return inner.symptoms();
    final rows = await _ownRows(LocalTable.symptoms,patientId,
        DateTime.fromMillisecondsSinceEpoch(0),_clock().add(const Duration(days: 1)));
    final list = <SymptomEntry>[
      for (final r in rows)
        SymptomEntry(
          _dt(r['noted_at']),
          List<String>.from(jsonDecode(r['symptoms'] as String) as List),
          (r['comment'] as String?) ?? '',
          alertId: r['alert_id'] as String?,
        ),
    ];
    // Du plus récent au plus ancien (comme le journal d'origine).
    return list.reversed.toList();
  }

  AlertItem _alertFromRow(Map<String, Object?> r) => AlertItem(
        id: r['id'] as String,
        patientId: r['patient_id'] as String,
        deliveryLabel: switch (r['sync_status']) {
          'synced' => 'Confirmée par le serveur',
          'failed' => 'Non confirmée · nouvel essai prévu',
          'syncing' => 'Synchronisation en cours',
          _ => 'Enregistrée localement · en attente',
        },
        patientName: (r['patient_name'] as String?) ?? '',
        type: r['type'] as String,
        severity:
            Severity.values.byName(r['severity'] as String),
        bpm: r['bpm'] as int?,
        durationS: r['duration_s'] as int,
        at: _dt(r['occurred_at']),
        status: AlertStatus.values.byName(r['status'] as String),
        note: r['note'] as String?,
        position: r['position'] as String?,
        simulated: r['simulated'] == 1 ? true : null,
      );

  @override
  Future<DoctorLink> myLink() => inner.myLink();

  @override
  Future<Thresholds> myThresholds() => inner.myThresholds();

  @override
  Future<DashboardStats> dashboard() => inner.dashboard();

  @override
  Future<List<Patient>> patients() => inner.patients();

  @override
  Future<Patient> patient(String id) => inner.patient(id);

  @override
  Future<Patient> acceptPatientCode(String code) => inner.acceptPatientCode(code);

  @override
  Future<void> setThresholds(String patientId, Thresholds thresholds) =>
      inner.setThresholds(patientId, thresholds);

  @override
  Future<void> updateAlert(String id, {AlertStatus? status, String? note}) =>
      inner.updateAlert(id, status: status, note: note);

  Future<void> editDoctorAlert(AlertItem alert,
      {AlertStatus? status, bool setNote = false, String? note}) {
    return inner.editDoctorAlert(alert, status: status, setNote: setNote, note: note);
  }
}
