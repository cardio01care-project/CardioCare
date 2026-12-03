import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'local/local_db.dart';
import 'local/local_store.dart';

/// Données de l'espace « Assistant médical » : liste des patients, demandes
/// d'association, suivi administratif des alertes. Aucune donnée médicale.
///
/// Avec une base locale ([db]) : tout est enregistré dans SQLite (par
/// compte), et chaque action est aussi ajoutée à la file `sync_queue`
/// (« opérations en attente de synchronisation ») pour être envoyée au
/// serveur dès que son endpoint existe. Le mot de passe d'un nouveau
/// patient n'est jamais conservé ici.
///
/// Sans base (tests) : tout reste en mémoire.

enum PatientState { associated, pending }

enum RequestState { pending, accepted, refused }

/// Suivi administratif d'une alerte (distinct de l'état médical de l'alerte).
enum FollowUp { toFollow, sent, seen, handled }

class SecPatient {
  SecPatient(this.id, this.name, this.contact, this.doctor, this.state,
      {this.age,
      this.sex,
      this.conditions = const [],
      this.code,
      this.codeExpiresAt,
      int? createdAt})
      : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  /// [contact] = l'e-mail du patient (même identifiant que l'inscription).
  final String id, name, contact, doctor;
  final int? age;
  final String? sex;
  final List<String> conditions;
  final int createdAt;
  PatientState state;
  String? code;
  DateTime? codeExpiresAt;
}

class AssocRequest {
  AssocRequest(this.id, this.patientName, this.doctor, this.date,
      {this.state = RequestState.pending, int? createdAt})
      : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;
  final String id, patientName, doctor;
  final DateTime date;
  final int createdAt;
  RequestState state;
}

class AdminAlert {
  AdminAlert(this.id, this.patientName, this.title, this.critical, this.date,
      {this.followUp = FollowUp.toFollow, int? createdAt})
      : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;
  final String id, patientName, title;
  final bool critical;
  final DateTime date;
  final int createdAt;
  FollowUp followUp;
}

class SecretaryStore extends ChangeNotifier {
  SecretaryStore(
      {this.db, this.userId = 'local', this.seedDemo = false, Uuid? uuid})
      : _uuid = uuid ?? const Uuid() {
    // Sans base : données d'exemple immédiates (aperçu / tests).
    if (db == null && seedDemo) _seed();
  }

  final LocalDb? db;

  /// Compte de la secrétaire : toutes ses lignes locales portent ce `user_id`.
  final String userId;

  /// Données d'exemple (debug uniquement), semées une seule fois.
  final bool seedDemo;
  final Uuid _uuid;

  final patients = <SecPatient>[];
  final requests = <AssocRequest>[];
  final alerts = <AdminAlert>[];
  bool loaded = false;

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  // ----------------------------------------------------------- chargement

  /// Lit la base locale (hors ligne, instantané). À appeler une fois.
  Future<void> load() async {
    final d = db;
    if (d == null) {
      loaded = true;
      notifyListeners();
      return;
    }
    try {
      var p = await d.secList(SecTable.patients, userId);
      var r = await d.secList(SecTable.requests, userId);
      var a = await d.secList(SecTable.alerts, userId);
      if (p.isEmpty &&
          r.isEmpty &&
          a.isEmpty &&
          seedDemo &&
          await d.cacheGet(userId, 'sec:seeded') == null) {
        _seed();
        for (final x in patients) {
          await _savePatient(x);
        }
        for (final x in requests) {
          await _saveRequest(x);
        }
        for (final x in alerts) {
          await _saveAlert(x);
        }
        await d.cachePut(userId, 'sec:seeded', '1', _now());
      } else {
        patients
          ..clear()
          ..addAll(p.map(_patientFromRow));
        requests
          ..clear()
          ..addAll(r.map(_requestFromRow));
        alerts
          ..clear()
          ..addAll(a.map(_alertFromRow));
      }
    } catch (e) {
      debugPrint('SecretaryStore.load : $e');
    }
    loaded = true;
    notifyListeners();
  }

  void _seed() {
    final now = DateTime.now();
    final t = _now();
    patients
      ..clear()
      ..addAll([
        SecPatient('P1', 'Camille Martin', 'camille@mail.fr', 'Dr Bennani',
            PatientState.associated,
            createdAt: t),
        SecPatient('P2', 'Yassine El Idrissi', 'yassine@mail.fr',
            'Dr Bennani', PatientState.associated,
            createdAt: t + 1),
        SecPatient('P3', 'Salma Alaoui', 'salma@mail.fr', 'Dr Bennani',
            PatientState.pending,
            code: 'INV-4K9TZ',
            codeExpiresAt: now.add(const Duration(days: 5)),
            createdAt: t + 2),
      ]);
    requests
      ..clear()
      ..addAll([
        AssocRequest('R1', 'Nadia Berrada', 'Dr Bennani',
            now.subtract(const Duration(hours: 3)),
            createdAt: t),
        AssocRequest('R2', 'Omar Tazi', 'Dr Bennani',
            now.subtract(const Duration(days: 1)),
            createdAt: t + 1),
      ]);
    alerts
      ..clear()
      ..addAll([
        AdminAlert('A1', 'Camille Martin', 'Alerte critique : rythme élevé',
            true, now.subtract(const Duration(minutes: 20)),
            createdAt: t),
        AdminAlert('A2', 'Yassine El Idrissi', 'Alerte : rythme bas', false,
            now.subtract(const Duration(hours: 2)),
            followUp: FollowUp.sent, createdAt: t + 1),
        AdminAlert('A3', 'Camille Martin', 'Alerte : rythme élevé', false,
            now.subtract(const Duration(days: 1)),
            followUp: FollowUp.handled, createdAt: t + 2),
      ]);
  }

  // ------------------------------------------------------ lignes ↔ modèles

  SecPatient _patientFromRow(Map<String, Object?> r) => SecPatient(
        r['id'] as String,
        r['name'] as String,
        (r['contact'] as String?) ?? '',
        (r['doctor'] as String?) ?? '',
        PatientState.values.asNameMap()[r['state']] ?? PatientState.pending,
        age: r['age'] as int?,
        sex: r['sex'] as String?,
        conditions:
            List<String>.from(jsonDecode((r['conditions'] as String?) ?? '[]') as List),
        code: r['code'] as String?,
        codeExpiresAt: r['code_expires_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['code_expires_at'] as int),
        createdAt: r['created_at'] as int,
      );

  AssocRequest _requestFromRow(Map<String, Object?> r) => AssocRequest(
        r['id'] as String,
        r['patient_name'] as String,
        (r['doctor'] as String?) ?? '',
        DateTime.fromMillisecondsSinceEpoch(r['requested_at'] as int),
        state: RequestState.values.asNameMap()[r['state']] ??
            RequestState.pending,
        createdAt: r['created_at'] as int,
      );

  AdminAlert _alertFromRow(Map<String, Object?> r) => AdminAlert(
        r['id'] as String,
        r['patient_name'] as String,
        r['title'] as String,
        ((r['critical'] as int?) ?? 0) == 1,
        DateTime.fromMillisecondsSinceEpoch(r['occurred_at'] as int),
        followUp:
            FollowUp.values.asNameMap()[r['follow_up']] ?? FollowUp.toFollow,
        createdAt: r['created_at'] as int,
      );

  Future<void> _savePatient(SecPatient p) => db!.secPut(SecTable.patients, {
        'id': p.id,
        'user_id': userId,
        'name': p.name,
        'contact': p.contact,
        'doctor': p.doctor,
        'state': p.state.name,
        'age': p.age,
        'sex': p.sex,
        'conditions': jsonEncode(p.conditions),
        'code': p.code,
        'code_expires_at': p.codeExpiresAt?.millisecondsSinceEpoch,
        'created_at': p.createdAt,
        'updated_at': _now(),
        'sync_status': SyncStatus.pending.name,
      });

  Future<void> _saveRequest(AssocRequest r) =>
      db!.secPut(SecTable.requests, {
        'id': r.id,
        'user_id': userId,
        'patient_name': r.patientName,
        'doctor': r.doctor,
        'requested_at': r.date.millisecondsSinceEpoch,
        'state': r.state.name,
        'created_at': r.createdAt,
        'updated_at': _now(),
        'sync_status': SyncStatus.pending.name,
      });

  Future<void> _saveAlert(AdminAlert a) => db!.secPut(SecTable.alerts, {
        'id': a.id,
        'user_id': userId,
        'patient_name': a.patientName,
        'title': a.title,
        'critical': a.critical ? 1 : 0,
        'occurred_at': a.date.millisecondsSinceEpoch,
        'follow_up': a.followUp.name,
        'created_at': a.createdAt,
        'updated_at': _now(),
        'sync_status': SyncStatus.pending.name,
      });

  /// Ajoute l'opération à la file d'envoi (jamais de mot de passe dedans).
  Future<void> _enqueue(String kind, Map<String, Object?> payload) =>
      db!.queuePut({
        'id': _uuid.v4(),
        'user_id': userId,
        'kind': kind,
        'payload': jsonEncode(payload),
        'attempts': 0,
        'last_error': null,
        'next_retry_at': 0,
        'created_at': _now(),
      });

  /// Écriture locale sans bloquer l'interface ; une erreur est journalisée.
  void _persist(Future<void> Function() job) {
    if (db == null) return;
    job().catchError((Object e) => debugPrint('SecretaryStore : $e'));
  }

  // ---------------------------------------------------------- statistiques

  int get associatedCount =>
      patients.where((p) => p.state == PatientState.associated).length;
  int get pendingRequests =>
      requests.where((r) => r.state == RequestState.pending).length;
  int get alertsToFollow =>
      alerts.where((a) => a.followUp == FollowUp.toFollow).length;

  static String newCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return 'INV-${List.generate(5, (_) => chars[r.nextInt(chars.length)]).join()}';
  }

  // --------------------------------------------------------------- actions

  /// Crée un compte patient (en attente). Mêmes informations que
  /// l'inscription du patient. Le code d'invitation n'est PAS généré ici :
  /// la secrétaire le génère elle-même ([generateCode]).
  SecPatient createPatient(
      {required String name,
      required String email,
      required int age,
      required String sex,
      List<String> conditions = const [],
      String doctor = 'Dr Bennani'}) {
    final p = SecPatient(_uuid.v4(), name, email, doctor, PatientState.pending,
        age: age, sex: sex, conditions: conditions);
    patients.add(p);
    _persist(() async {
      await _savePatient(p);
      await _enqueue('sec.patient.create', {
        'id': p.id,
        'name': name,
        'email': email,
        'age': age,
        'sex': sex,
        'conditions': conditions,
        'doctor': doctor,
      });
    });
    notifyListeners();
    return p;
  }

  /// Génère (ou régénère) le code d'invitation, valable 7 jours.
  void generateCode(SecPatient p) {
    p.code = newCode();
    p.codeExpiresAt = DateTime.now().add(const Duration(days: 7));
    _persist(() async {
      await _savePatient(p);
      await _enqueue('sec.code.generate', {
        'patient_id': p.id,
        'code': p.code,
        'expires_at': p.codeExpiresAt!.millisecondsSinceEpoch,
      });
    });
    notifyListeners();
  }

  void answer(AssocRequest r, bool accept) {
    r.state = accept ? RequestState.accepted : RequestState.refused;
    _persist(() async {
      await _saveRequest(r);
      await _enqueue('sec.request.answer', {'id': r.id, 'accept': accept});
    });
    notifyListeners();
  }

  void setFollowUp(AdminAlert a, FollowUp f) {
    a.followUp = f;
    _persist(() async {
      await _saveAlert(a);
      await _enqueue('sec.alert.followup', {'id': a.id, 'follow_up': f.name});
    });
    notifyListeners();
  }
}
