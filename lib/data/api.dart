import '../domain/analysis_engine.dart';
import 'models.dart';

abstract class CardioApi {

  Stream<void> get changes;

  Future<UserProfile> signIn(String email, String password, Role role);
  Future<UserProfile> register({required String email, required String password, required Role role,
      required String name, int? age, String? sex, List<String> conditions, String? specialty});
  Future<void> signOut();
  Future<void> resetPassword(String email);


  Future<DoctorLink> myLink();

  Future<DoctorLink> redeemDoctorCode(String code);
  Future<Thresholds> myThresholds();
  Future<void> pushMeasurement(int bpm, bool simulated);
  
  Future<void> sendAlert(AlertDraft draft, {required bool simulated});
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
