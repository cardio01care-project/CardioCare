import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../domain/analysis_engine.dart';
import '../api.dart';
import '../local/alert_cache.dart';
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

  /// Vrai si l'erreur vient d'un problème de réseau (pas d'Internet), comme
  /// dans `AppState` : sert à décider si une action médecin doit être mise en
  /// file plutôt que simplement échouer.
  static bool _isNetworkError(Object e) {
    final s = e.toString();
    return s.contains('SocketException') ||
        s.contains('ClientException') ||
        s.contains('Failed host lookup') ||
        s.contains('TimeoutException');
  }

  /// Ajoute une opération à la file de synchronisation (`sync_queue`) pour le
  /// compte connecté. Ne contient jamais de mot de passe.
  Future<void> _enqueueDoctorOp(String kind, Map<String, Object?> payload) {
    final d = db, u = userId;
    if (d == null || u == null) return Future<void>.value();
    return d.queuePut({
      'id': _uuid.v4(),
      'user_id': u,
      'kind': kind,
      'payload': jsonEncode(payload),
      'attempts': 0,
      'last_error': null,
      'next_retry_at': 0,
      'created_at': _ms(_clock()),
    });
  }

  /// Superpose, sur [list], les modifications d'alertes et de seuils que le
  /// médecin a faites hors ligne et qui ne sont pas encore confirmées par le
  /// serveur (toujours dans `sync_queue` : voir `updateAlert`/`setThresholds`).
  /// Idempotent : rejouer la même valeur une fois le serveur à jour ne change
  /// rien.
  Future<List<AlertItem>> _applyPendingAlertEdits(
      LocalDb d, String u, List<AlertItem> list) async {
    final ops = await d.queueAllOfKind(u, 'doctor.alert.update');
    if (ops.isEmpty) return list;
    final byId = {for (final a in list) a.id: a};
    for (final op in ops) {
      final p = jsonDecode(op['payload'] as String) as Map;
      final id = p['id'] as String?;
      final a = id == null ? null : byId[id];
      if (a == null) continue;
      byId[id!] = a.copyWith(
        status: p['status'] == null
            ? null
            : AlertStatus.values.asNameMap()[p['status']],
        note: p['note'] as String?,
      );
    }
    return [for (final a in list) byId[a.id] ?? a];
  }

  Future<List<Patient>> _applyPendingThresholds(
      LocalDb d, String u, List<Patient> list) async {
    final ops = await d.queueAllOfKind(u, 'doctor.thresholds.set');
    if (ops.isEmpty) return list;
    final byId = {for (final p in list) p.id: p};
    for (final op in ops) {
      final p = jsonDecode(op['payload'] as String) as Map;
      final id = p['patientId'] as String?;
      final patient = id == null ? null : byId[id];
      if (patient == null) continue;
      byId[id!] = patient.copyWith(
          thresholds: Thresholds(
              low: p['low'] as int,
              high: p['high'] as int,
              minDurationS: p['minDurationS'] as int));
    }
    return [for (final p in list) byId[p.id] ?? p];
  }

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
      // Médecin : lu depuis le serveur, avec repli sur le dernier cache connu
      // hors ligne, et superposition des modifications pas encore confirmées
      // (voir `updateAlert`).
      final d = db, u = userId;
      List<AlertItem> list;
      try {
        list = await inner.alerts(
            patientId: patientId, severity: severity, status: status);
        if (d != null && u != null) {
          try {
            await d.cachePut(u, 'alerts', encodeAlerts(list), _ms(_clock()));
          } catch (_) {}
        }
      } catch (e) {
        if (d == null || u == null) rethrow;
        final c = await d.cacheGet(u, 'alerts');
        if (c == null) rethrow;
        list = decodeAlerts(c.$1)
            .where((a) =>
                (severity == null || a.severity == severity) &&
                (status == null || a.status == status))
            .toList();
      }
      if (d != null && u != null) {
        list = await _applyPendingAlertEdits(d, u, list);
      }
      return list;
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
    List<Patient> list;
    try {
      list = await inner.patients();
      patientsFromCache = false;
      patientsCachedAt = _clock();
      if (d != null && u != null) {
        try {
          await d.cachePut(
              u, 'patients', encodePatients(list), _ms(_clock()));
        } catch (_) {}
      }
    } catch (_) {
      // Hors ligne : dernière liste connue pour ce compte, datée.
      if (d == null || u == null) rethrow;
      final c = await d.cacheGet(u, 'patients');
      if (c == null) rethrow;
      patientsFromCache = true;
      patientsCachedAt = DateTime.fromMillisecondsSinceEpoch(c.$2);
      list = decodePatients(c.$1);
    }
    if (d != null && u != null) {
      list = await _applyPendingThresholds(d, u, list);
    }
    return list;
  }

  @override
  Future<Patient> patient(String id) => inner.patient(id);

  /// Association d'un patient par code d'invitation. Contrairement aux autres
  /// actions du médecin, le code doit être validé par le serveur (impossible
  /// de deviner hors ligne le patient réel qui correspond au code) : l'appel
  /// est donc tenté en ligne d'abord. S'il échoue pour une raison réseau (pas
  /// pour un code invalide), il est mis en file pour être rejoué
  /// automatiquement, et [PendingSyncException] est levée pour que l'écran
  /// l'affiche comme une confirmation, pas une erreur.
  @override
  Future<Patient> acceptPatientCode(String code) async {
    try {
      final p = await inner.acceptPatientCode(code);
      final d = db, u = userId;
      if (d != null && u != null) {
        final c = await d.cacheGet(u, 'patients');
        if (c != null) {
          final list = decodePatients(c.$1);
          if (!list.any((x) => x.id == p.id)) {
            await d.cachePut(
                u, 'patients', encodePatients([...list, p]), c.$2);
          }
        }
      }
      return p;
    } catch (e) {
      if (!_isNetworkError(e)) rethrow;
      await _enqueueDoctorOp('doctor.patient.accept', {'code': code});
      _sync?.trigger();
      throw const PendingSyncException(
          "Pas de connexion : le code a été enregistré et sera traité "
          'automatiquement dès que vous serez de nouveau en ligne.');
    }
  }

  /// Toujours écrit en file d'abord (optimiste) : le médecin voit le
  /// changement tout de suite, avec ou sans Internet. `alerts()`/`patients()`
  /// superposent cette file sur toute lecture tant qu'elle n'est pas
  /// confirmée par le serveur (`_applyPendingThresholds`/`_applyPendingAlertEdits`),
  /// donc aucune autre écriture locale n'est nécessaire ici.
  @override
  Future<void> setThresholds(String patientId, Thresholds t) async {
    if (db == null || userId == null) {
      return inner.setThresholds(patientId, t);
    }
    await _enqueueDoctorOp('doctor.thresholds.set', {
      'patientId': patientId,
      'low': t.low,
      'high': t.high,
      'minDurationS': t.minDurationS,
    });
    _changes.add(null);
    _sync?.trigger();
  }

  /// Toujours écrit en file d'abord (optimiste) : voir [setThresholds].
  @override
  Future<void> updateAlert(String id, {AlertStatus? status, String? note}) async {
    if (db == null || userId == null) {
      return inner.updateAlert(id, status: status, note: note);
    }
    await _enqueueDoctorOp('doctor.alert.update', {
      'id': id,
      if (status != null) 'status': status.name,
      if (note != null) 'note': note,
    });
    _changes.add(null);
    _sync?.trigger();
  }
}
