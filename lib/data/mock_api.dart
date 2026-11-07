import 'dart:async';
import 'dart:math';
import '../domain/analysis_engine.dart';
import 'api.dart';
import 'models.dart';


class MockApi implements CardioApi {
  final _changes = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => _changes.stream;

  static const _me = 'P-1024';
  UserProfile? _user;
  DoctorLink _link = const DoctorLink(LinkStatus.none);
  final List<SymptomEntry> _symptoms = [];
  int _seq = 100;

  DateTime _ago(int minutes) => DateTime.now().subtract(Duration(minutes: minutes));

  late List<Patient> _patients = [
    Patient(id: 'P-1024', code: 'P-1024', name: 'Ali Saadi', age: 42, sex: 'Homme', conditions: const ['Hypertension', 'Diabète'],
        status: Severity.critical, lastBpm: 135, lastAt: _ago(3)),
    Patient(id: 'P-1031', code: 'P-1031', name: 'Sara El Idrissi', age: 35, sex: 'Femme', status: Severity.attention, lastBpm: 118, lastAt: _ago(250)),
    Patient(id: 'P-1040', code: 'P-1040', name: 'Omar Benali', age: 45, sex: 'Homme', conditions: const ['Arythmie'], status: Severity.attention, lastBpm: 45, lastAt: _ago(330)),
    Patient(id: 'P-1052', code: 'P-1052', name: 'Leila Amrani', age: 58, sex: 'Femme', status: Severity.normal, lastBpm: 68, lastAt: _ago(300)),
    Patient(id: 'P-1067', code: 'P-1067', name: 'Amine Farhat', age: 51, sex: 'Homme', status: Severity.attention, lastBpm: 110, lastAt: _ago(1600)),
  ];

  late final List<AlertItem> _alerts = [
    AlertItem(id: 'a1', patientId: 'P-1024', patientName: 'Ali Saadi', type: 'tachycardia', severity: Severity.critical, bpm: 135, durationS: 45, at: _ago(3), position: '36.7538, 3.0588'),
    AlertItem(id: 'a2', patientId: 'P-1031', patientName: 'Sara El Idrissi', type: 'tachycardia', severity: Severity.attention, bpm: 118, durationS: 8, at: _ago(250), status: AlertStatus.seen),
    AlertItem(id: 'a3', patientId: 'P-1040', patientName: 'Omar Benali', type: 'bradycardia', severity: Severity.attention, bpm: 45, durationS: 30, at: _ago(330), status: AlertStatus.inProgress),
    AlertItem(id: 'a4', patientId: 'P-1052', patientName: 'Leila Amrani', type: 'tachycardia', severity: Severity.critical, bpm: 122, durationS: 40, at: _ago(1100), status: AlertStatus.handled),
  ];

  @override
  Future<UserProfile> signIn(String email, String password, Role role) async {
    await Future.delayed(const Duration(milliseconds: 500));
    if (email.trim().isEmpty || password.isEmpty) throw Exception('E-mail et mot de passe requis.');
    if (role == Role.doctor) {
      return _user = const UserProfile(id: 'D-01', name: 'Dr. Yassine El Amrani', role: Role.doctor, specialty: 'Cardiologie');
    }
    _link = const DoctorLink(LinkStatus.accepted, doctorName: 'Dr. Yassine El Amrani', specialty: 'Cardiologie');
    return _user = const UserProfile(id: _me, name: 'Ali Saadi', role: Role.patient, age: 42, sex: 'Homme', conditions: ['Hypertension', 'Diabète']);
  }

  @override
  Future<UserProfile> register({required String email, required String password, required Role role, required String name,
      int? age, String? sex, List<String> conditions = const [], String? specialty}) async {
    await Future.delayed(const Duration(milliseconds: 500));
    if (role == Role.patient) _link = const DoctorLink(LinkStatus.none);
    return _user = UserProfile(id: role == Role.doctor ? 'D-01' : _me, name: name, role: role, age: age, sex: sex, conditions: conditions, specialty: specialty);
  }

  @override
  Future<void> signOut() async => _user = null;

  @override
  Future<void> resetPassword(String email) async {}

  @override
  Future<DoctorLink> myLink() async => _link;

  @override
  Future<DoctorLink> redeemDoctorCode(String code) async {
    await Future.delayed(const Duration(milliseconds: 500));
    if (code.trim().length < 4) throw Exception("Code d'invitation invalide.");
    _link = const DoctorLink(LinkStatus.pending, doctorName: 'Dr. Yassine El Amrani', specialty: 'Cardiologie');
    Timer(const Duration(seconds: 6), () { 
      _link = const DoctorLink(LinkStatus.accepted, doctorName: 'Dr. Yassine El Amrani', specialty: 'Cardiologie');
      _changes.add(null);
    });
    return _link;
  }

  Thresholds _thr = const Thresholds();
  @override
  Future<Thresholds> myThresholds() async => _patients.firstWhere((p) => p.id == _me).thresholds;

  @override
  Future<void> pushMeasurement(int bpm, bool simulated) async {}

  @override
  Future<void> sendAlert(AlertDraft d, {required bool simulated}) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _alerts.insert(0, AlertItem(id: 'a${_seq++}', patientId: _me, patientName: _user?.name ?? 'Ali Saadi', type: d.type,
        severity: d.severity, bpm: d.bpm, durationS: d.durationS, at: DateTime.now(), simulated: simulated));
    _changes.add(null);
  }

  @override
  Future<void> addSymptoms(List<String> s, String comment, {String? alertId}) async =>
      _symptoms.insert(0, SymptomEntry(DateTime.now(), s, comment, alertId: alertId));

  @override
  Future<List<SymptomEntry>> symptoms() async => List.of(_symptoms);

  @override
  Future<List<Reading>> readings(String patientId, DateTime from, DateTime to) async {
    final end = to.isAfter(DateTime.now()) ? DateTime.now() : to;
    if (!end.isAfter(from)) return [];
    final totalMin = end.difference(from).inMinutes;
    final step = max(5, totalMin ~/ 180);
    final rnd = Random(patientId.hashCode);
    final base = 66 + rnd.nextInt(12);
    final out = <Reading>[];
    for (var m = 0; m <= totalMin; m += step) {
      final t = from.add(Duration(minutes: m));
      var v = base + 7 * sin(t.millisecondsSinceEpoch / 2400000) + rnd.nextInt(5) - 2;
      if (t.hour == 8 && t.minute < 30) v += 25;
      out.add(Reading(t, v.round()));
    }
    return out;
  }

  @override
  Future<List<AlertItem>> alerts({String? patientId, Severity? severity, AlertStatus? status}) async {
    final l = _alerts.where((a) =>
        (patientId == null || a.patientId == patientId) && (severity == null || a.severity == severity) && (status == null || a.status == status)).toList();
    l.sort((a, b) => b.at.compareTo(a.at));
    return l;
  }

  @override
  Future<DashboardStats> dashboard() async => DashboardStats(
      _patients.length, _alerts.where((a) => a.status != AlertStatus.handled).length, _patients.where((p) => p.status != Severity.normal).length);

  @override
  Future<List<Patient>> patients() async => List.of(_patients);

  @override
  Future<Patient> patient(String id) async => _patients.firstWhere((p) => p.id == id);

  @override
  Future<Patient> acceptPatientCode(String code) async {
    await Future.delayed(const Duration(milliseconds: 500));
    if (code.trim().length < 4) throw Exception("Code d'invitation invalide.");
    final p = Patient(id: 'P-${1100 + _patients.length}', code: 'P-${1100 + _patients.length}', name: 'Nadia Karim', age: 38, sex: 'Femme',
        lastBpm: 72, lastAt: _ago(2));
    _patients = [..._patients, p];
    _changes.add(null);
    return p;
  }

  @override
  Future<void> setThresholds(String patientId, Thresholds t) async {
    _thr = t;
    _patients = [for (final p in _patients) p.id == patientId ? p.copyWith(thresholds: t) : p];
    _changes.add(null);
  }

  @override
  Future<void> updateAlert(String id, {AlertStatus? status, String? note}) async {
    final i = _alerts.indexWhere((a) => a.id == id);
    if (i >= 0) _alerts[i] = _alerts[i].copyWith(status: status, note: note);
    _changes.add(null);
  }
}
