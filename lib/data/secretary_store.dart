import 'dart:math';

import 'package:flutter/foundation.dart';

/// Données de l'espace « Assistant médical ».
///
/// DÉMO : tout est en mémoire (données d'exemple) en attendant les tables et
/// les fonctions Supabase. Cette classe sera remplacée par un accès réel ;
/// les écrans n'auront pas à changer. Aucune donnée médicale ici.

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
      this.codeExpiresAt});

  /// [contact] = l'e-mail du patient (même identifiant que l'inscription).
  final String id, name, contact, doctor;
  final int? age;
  final String? sex;
  final List<String> conditions;
  PatientState state;
  String? code;
  DateTime? codeExpiresAt;
}

class AssocRequest {
  AssocRequest(this.id, this.patientName, this.doctor, this.date,
      {this.state = RequestState.pending});
  final String id, patientName, doctor;
  final DateTime date;
  RequestState state;
}

class AdminAlert {
  AdminAlert(this.id, this.patientName, this.title, this.critical, this.date,
      {this.followUp = FollowUp.toFollow});
  final String id, patientName, title;
  final bool critical;
  final DateTime date;
  FollowUp followUp;
}

class SecretaryStore extends ChangeNotifier {
  SecretaryStore() {
    final now = DateTime.now();
    patients.addAll([
      SecPatient('P1', 'Camille Martin', 'camille@mail.fr', 'Dr Bennani',
          PatientState.associated),
      SecPatient('P2', 'Yassine El Idrissi', 'yassine@mail.fr', 'Dr Bennani',
          PatientState.associated),
      SecPatient('P3', 'Salma Alaoui', 'salma@mail.fr', 'Dr Bennani',
          PatientState.pending,
          code: 'INV-4K9TZ', codeExpiresAt: now.add(const Duration(days: 5))),
    ]);
    requests.addAll([
      AssocRequest('R1', 'Nadia Berrada', 'Dr Bennani',
          now.subtract(const Duration(hours: 3))),
      AssocRequest('R2', 'Omar Tazi', 'Dr Bennani',
          now.subtract(const Duration(days: 1))),
    ]);
    alerts.addAll([
      AdminAlert('A1', 'Camille Martin', 'Alerte critique : rythme élevé',
          true, now.subtract(const Duration(minutes: 20))),
      AdminAlert('A2', 'Yassine El Idrissi', 'Alerte : rythme bas', false,
          now.subtract(const Duration(hours: 2)),
          followUp: FollowUp.sent),
      AdminAlert('A3', 'Camille Martin', 'Alerte : rythme élevé', false,
          now.subtract(const Duration(days: 1)),
          followUp: FollowUp.handled),
    ]);
  }

  final patients = <SecPatient>[];
  final requests = <AssocRequest>[];
  final alerts = <AdminAlert>[];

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
    final p = SecPatient('P${patients.length + 1}', name, email, doctor,
        PatientState.pending,
        age: age, sex: sex, conditions: conditions);
    patients.add(p);
    notifyListeners();
    return p;
  }

  /// Génère (ou régénère) le code d'invitation, valable 7 jours.
  void generateCode(SecPatient p) {
    p.code = newCode();
    p.codeExpiresAt = DateTime.now().add(const Duration(days: 7));
    notifyListeners();
  }

  void answer(AssocRequest r, bool accept) {
    r.state = accept ? RequestState.accepted : RequestState.refused;
    notifyListeners();
  }

  void setFollowUp(AdminAlert a, FollowUp f) {
    a.followUp = f;
    notifyListeners();
  }
}
