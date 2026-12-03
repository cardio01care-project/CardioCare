import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../domain/analysis_engine.dart';
import '../api.dart';
import '../local/local_db.dart';
import '../local/local_store.dart';
import '../local/patient_cache.dart';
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
/// [inner] (aujourd'hui `MockApi`, plus tard l'API Supabase).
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
    this.maxChartPoints = 360,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _clock = clock ?? DateTime.now {
    _innerSub = inner.changes.listen((_) => _changes.add(null));
  }

  final CardioApi inner;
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

  /// Nombre maximal de points renvoyés à un graphique (moyennes par blocs).
  final int maxChartPoints;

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

  /// À appeler une fois après la création : nettoyage du cache ancien.
  void start() {
    unawaited(purgeOld().catchError((Object _) {}));
  }

  SyncService? _sync;

  /// Branche la synchronisation vers le serveur. Les écritures locales la
  /// déclenchent ; [serverConnected] suit sa disponibilité.
  void attachSync(SyncService service) {
    _sync = service;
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

  /// Date à laquelle la liste de patients affichée a été reçue du serveur
  /// (pour ne pas présenter d'anciennes données comme actuelles).
  DateTime? patientsCachedAt;

  /// Vrai si la dernière liste de patients vient du cache (hors ligne).
  bool patientsFromCache = false;

  void dispose() {
    _sync?.dispose();
    _innerSub?.cancel();
    _changes.close();
  }

  /// Supprime les lignes déjà synchronisées plus anciennes que [retention].
  /// Les lignes en attente ne sont jamais supprimées.
  Future<void> purgeOld() async {
    final before = _clock().subtract(retention);
    for (final table in LocalTable.values) {
      await store.purgeSynced(table, before: before);
    }
  }

  bool _isMine(String? patientId) =>
      ownPatientId != null && patientId == ownPatientId;

  static int _ms(DateTime d) => d.toUtc().millisecondsSinceEpoch;
  static DateTime _dt(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms as int);

  // ---------------------------------------------------------------- écriture

  @override
  Future<void> pushMeasurement(int bpm, bool simulated) async {
    final patientId = ownPatientId;
    if (patientId == null) return;
    final now = _ms(_clock());
    await store.put(LocalTable.measurements, {
      'id': _uuid.v4(),
      'patient_id': patientId,
      'bpm': bpm,
      'simulated': simulated ? 1 : 0,
      'measured_at': now,
      'created_at': now,
      'updated_at': now,
      'sync_status': SyncStatus.pending.name,
    });
    _sync?.trigger();
  }

  @override
  Future<void> sendAlert(AlertDraft draft, {required bool simulated}) async {
    final patientId = ownPatientId;
    if (patientId == null) {
      return inner.sendAlert(draft, simulated: simulated);
    }
    final now = _ms(_clock());
    await store.put(LocalTable.alerts, {
      'id': _uuid.v4(),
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
    final rows = await store.between(LocalTable.measurements,
        patientId: patientId, from: from, to: to);
    final all = <Reading>[
      for (final r in rows) Reading(_dt(r['measured_at']), r['bpm'] as int),
    ];
    return _downsample(all);
  }

  @override
  Future<List<AlertItem>> alerts(
      {String? patientId, Severity? severity, AlertStatus? status}) async {
    if (!_isMine(patientId)) {
      return inner.alerts(
          patientId: patientId, severity: severity, status: status);
    }
    final rows = await store.between(LocalTable.alerts,
        patientId: ownPatientId!,
        from: DateTime.fromMillisecondsSinceEpoch(0),
        to: _clock().add(const Duration(days: 1)));
    final list = <AlertItem>[
      for (final r in rows) _alertFromRow(r),
    ].where((a) =>
        (severity == null || a.severity == severity) &&
        (status == null || a.status == status)).toList();
    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  }

  @override
  Future<List<SymptomEntry>> symptoms() async {
    final patientId = ownPatientId;
    if (patientId == null) return inner.symptoms();
    final rows = await store.between(LocalTable.symptoms,
        patientId: patientId,
        from: DateTime.fromMillisecondsSinceEpoch(0),
        to: _clock().add(const Duration(days: 1)));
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
        patientName: (r['patient_name'] as String?) ?? '',
        type: r['type'] as String,
        severity: Severity.values.asNameMap()[r['severity']] ??
            Severity.attention,
        bpm: r['bpm'] as int?,
        durationS: (r['duration_s'] as int?) ?? 0,
        at: _dt(r['occurred_at']),
        status:
            AlertStatus.values.asNameMap()[r['status']] ?? AlertStatus.sent,
        note: r['note'] as String?,
        position: r['position'] as String?,
        simulated: ((r['simulated'] as int?) ?? 0) == 1,
      );

  /// Réduit le nombre de points pour les graphiques (moyenne par blocs) : une
  /// mesure toutes les 5 s donne plus de 17 000 points par jour.
  List<Reading> _downsample(List<Reading> all) {
    if (all.length <= maxChartPoints) return all;
    final size = (all.length / maxChartPoints).ceil();
    final out = <Reading>[];
    for (var i = 0; i < all.length; i += size) {
      final end = i + size > all.length ? all.length : i + size;
      var sum = 0;
      for (var j = i; j < end; j++) {
        sum += all[j].bpm;
      }
      out.add(Reading(all[i + (end - i) ~/ 2].at, (sum / (end - i)).round()));
    }
    return out;
  }

  // ------------------------------------------------- délégué à l'API d'origine

  @override
  Future<DoctorLink> myLink() => inner.myLink();

  @override
  Future<DoctorLink> redeemDoctorCode(String code) =>
      inner.redeemDoctorCode(code);

  @override
  Future<Thresholds> myThresholds() => inner.myThresholds();

  @override
  Future<DashboardStats> dashboard() async {
    final stats = await inner.dashboard();
    patientsFromCache = false;
    patientsCachedAt = _clock();
    return stats;
  }

  @override
  Future<List<Patient>> patients() async {
    final d = db, u = userId;
    try {
      final list = await inner.patients();
      patientsFromCache = false;
      patientsCachedAt = _clock();
      if (d != null && u != null) {
        try {
          await d.cachePut(
              u, 'patients', encodePatients(list), _ms(_clock()));
        } catch (_) {}
      }
      return list;
    } catch (_) {
      // Hors ligne : dernière liste connue pour ce compte, datée.
      if (d != null && u != null) {
        final c = await d.cacheGet(u, 'patients');
        if (c != null) {
          patientsFromCache = true;
          patientsCachedAt = DateTime.fromMillisecondsSinceEpoch(c.$2);
          return decodePatients(c.$1);
        }
      }
      rethrow;
    }
  }

  @override
  Future<Patient> patient(String id) => inner.patient(id);

  @override
  Future<Patient> acceptPatientCode(String code) =>
      inner.acceptPatientCode(code);

  @override
  Future<void> setThresholds(String patientId, Thresholds t) =>
      inner.setThresholds(patientId, t);

  @override
  Future<void> updateAlert(String id, {AlertStatus? status, String? note}) =>
      inner.updateAlert(id, status: status, note: note);
}
