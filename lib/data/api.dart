import '../domain/analysis_engine.dart';
import 'models.dart';

/// Levée quand une action ne peut pas être confirmée tout de suite par le
/// serveur (pas de connexion) mais a été enregistrée pour être rejouée
/// automatiquement au retour d'Internet. Ce n'est pas un échec : l'appelant
/// doit afficher [message], pas une erreur.
class PendingSyncException implements Exception {
  const PendingSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Unavailable implements Exception {
  const Unavailable();
  @override
  String toString() => 'Non disponible';
}

abstract class CardioApi {

  Stream<void> get changes;

  Future<DoctorLink> myLink();

  Future<Thresholds> myThresholds();
  Future<void> pushMeasurement(int bpm, bool simulated,
      {String? id, DateTime? measuredAt});
  
  Future<void> sendAlert(AlertDraft draft,
      {required bool simulated, String? id});
  Future<void> addSymptoms(List<String> symptoms, String comment, {String? alertId});
  Future<List<SymptomEntry>> symptoms();

  Future<List<Reading>> readings(String patientId, DateTime from, DateTime to);
  Future<List<AlertItem>> alerts({String? patientId, Severity? severity, AlertStatus? status});


  Future<DashboardStats> dashboard();
  Future<List<Patient>> patients();
  Future<Patient> patient(String id);
  
  Future<Patient> acceptPatientCode(String code);
  Future<void> setThresholds(String patientId, Thresholds t);
  Future<void> updateAlert(String id, {AlertStatus? status, String? note});
}
