import 'dart:async';

import 'package:flutter/foundation.dart';

import 'local/local_db.dart';
import 'local/authorized_reads.dart';
import 'models.dart';

/// Administrative data from Supabase and its authorized read cache.
enum PatientState { associated, pending }

enum RequestState { pending, accepted, refused }

/// Suivi administratif d'une alerte (distinct de l'état médical de l'alerte).
enum FollowUp { toFollow, sent, seen, handled }

class SecPatient {
  SecPatient(this.id, this.name, this.contact, this.doctor, this.state,
      {this.age,
      this.sex,
      this.requestId,
      this.onboardingStatus,
      this.conditions = const [],
      this.code,
      this.codeExpiresAt,
      int? createdAt})
      : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  /// [contact] = l'e-mail du patient (même identifiant que l'inscription).
  final String id, name, contact, doctor;
  final String? requestId, onboardingStatus;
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
      {this.state = RequestState.pending, this.patientId,
      this.identityVerified = false, this.awaitingAssociationRequest = false,
      int? createdAt})
      : createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;
  final String id, patientName, doctor;
  final DateTime date;
  final int createdAt;
  final String? patientId;
  final bool identityVerified;
  final bool awaitingAssociationRequest;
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
  SecretaryStore({required this.userId, this.db});

  final String userId;
  final LocalDb? db;

  final patients = <SecPatient>[];
  final requests = <AssocRequest>[];
  int get pendingRequests =>
      requests.where((request) => request.state == RequestState.pending).length;
  final alerts = <AdminAlert>[];
  bool loaded = false;

  bool officialMode = false;
  String officialStatus = 'Chargement des patients...';

  bool _disposed = false;
  Future<void>? _patientPull;
  Timer? _patientTimer;
  int _patientEpoch = 0;

  late AuthorizedReads _reads;
  bool Function()? _currentSecretary;
  bool Function()? _offlineSecretary;
  Future<Object?> Function()? _fetchPatients;

  bool get _current => !_disposed && (_currentSecretary?.call() ?? false);

  @override
  void dispose() {
    _disposed = true;
    _patientTimer?.cancel();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  List<SecPatient> _decodeOfficialPatients(Object? raw) {
    if (raw is! List) {
      throw const FormatException('Liste serveur invalide');
    }

    final result = <SecPatient>[];
    final ids = <String>{};

    for (final row in raw) {
      if (row is! Map) {
        throw const FormatException('Patient invalide');
      }

      final id = row['patient_id'];
      final name = row['full_name'];
      final email = row['email'];
      final status = row['onboarding_status'];

      if (id is! String ||
          !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id) ||
          !ids.add(id) ||
          name is! String ||
          email is! String ||
          !const [
            'active',
            'activated',
            'inactive',
            'expired',
            'approved',
            'verified',
            'pending_identity',
          ].contains(status)) {
        throw const FormatException('Patient serveur invalide');
      }

      result.add(SecPatient(
        id,
        name,
        email,
        'Médecin rattaché',
        status == 'active' ? PatientState.associated : PatientState.pending,
        requestId: row['request_id'] as String?,
        onboardingStatus: status as String,
      ));
    }

    return result;
  }

  Future<Object?> Function()? _fetchRequests;
  Future<void> Function(String)? _approveRequest;

  bool _requestsBusy = false;
  bool _requestsFresh = false;
  String requestsStatus = 'Chargement des demandes...';

  bool get canApproveOfficial =>
      officialMode &&
      _current &&
      !_requestsBusy &&
      _requestsFresh &&
      _offlineSecretary?.call() == false &&
      _approveRequest != null;

  // Only the creator receives a request_id. Legacy requests omit patient_id.
  bool ownsPendingRequest(AssocRequest request) =>
      request.state == RequestState.pending &&
      patients.any((p) =>
          p.state == PatientState.pending &&
          p.requestId == request.id &&
          (request.patientId == null || request.patientId == p.id));

  List<AssocRequest> _decodeOfficialRequests(Object? raw) {
    if (raw is! List) throw const FormatException('Demandes invalides');
    final ids = <String>{};
    return raw.map<AssocRequest>((row) {
      if (row is! Map) throw const FormatException('Demande invalide');
      final id = row['request_id'];
      final name = row['patient_name'];
      final date = row['verified_at'];
      final status = row['status'];
      if (id is! String ||
          !RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$')
              .hasMatch(id) ||
          !ids.add(id) ||
          name is! String ||
          date is! String ||
          !const ['pending', 'accepted'].contains(status)) {
        throw const FormatException('Demande serveur invalide');
      }
      return AssocRequest(
        id,
        name,
        'Médecin rattaché',
        DateTime.parse(date),
        patientId: row['patient_id'] as String?,
        identityVerified: row['identity_verified'] == true,
        awaitingAssociationRequest:
            row['patient_id'] != null && row['identity_verified'] == null,
        state:
            status == 'accepted' ? RequestState.accepted : RequestState.pending,
      );
    }).toList();
  }

  Future<void> refreshOfficialRequests() async {
    if (!_current || _requestsBusy || _fetchRequests == null) return;
    _requestsBusy = true;
    _requestsFresh = false;
    try {
      final list = await _reads.transaction(() async {
        _reads.check(Role.secretary);
        final raw = await _reads.read('requests', () async => (await _fetchRequests!()) as Object);
        return _decodeOfficialRequests(raw);
      });
      if (!_current) return;
      requests
        ..clear()
        ..addAll(list);
      requestsStatus = _reads.offline() ? 'Hors ligne • Dernières demandes synchronisées' : '${list.length} demande(s) synchronisée(s).';
      _requestsFresh = !_reads.offline();
    } catch (_) {
      if (_current) {
        requests.clear();
        requestsStatus = 'Synchronisation des demandes indisponible.';
      }
    } finally {
      _requestsBusy = false;
      if (_current) notifyListeners();
    }
  }

  Future<bool> approveOfficialRequest(AssocRequest r) async {
    if (!canApproveOfficial ||
        !ownsPendingRequest(r) ||
        !requests.contains(r)) {
      return false;
    }

    _requestsBusy = true;
    _requestsFresh = false;
    notifyListeners();
    var confirmed = false;
    try {
      await _approveRequest!(r.id);
      confirmed = true;
    } catch (_) {
      // Une réponse perdue ne signifie pas un refus serveur.
    } finally {
      _requestsBusy = false;
      if (_current) {
        requests.clear();
        requestsStatus = confirmed
            ? 'Approbation confirmée. Actualisation...'
            : 'Approbation non confirmée. Actualisation...';
        notifyListeners();
      }
    }
    if (confirmed) {
      await refreshAfterAssociation();
    } else if (_current) {
      await refreshOfficialRequests();
    }
    return confirmed && _current;
  }

  Future<void> refreshAfterAssociation() async {
    if (!_current) return;
    // A poll started before confirmation cannot supply the new badge.
    _patientEpoch++;
    _requestsFresh = false;
    notifyListeners();
    await refreshOfficialPatients();
    await refreshOfficialRequests();
  }

  Future<void> startOfficialPatients({
    required AuthorizedReads reads,
    required bool Function() current,
    required bool Function() offline,
    required Future<Object?> Function() fetch,
    Future<Object?> Function()? fetchRequests,
    Future<void> Function(String)? approveRequest,
  }) async {
    if (_disposed || officialMode) return;

    officialMode = true;
    _currentSecretary = current;
    _offlineSecretary = offline;
    _fetchPatients = fetch;
    _fetchRequests = fetchRequests;
    _approveRequest = approveRequest;
    if (reads.user != userId || reads.role != Role.secretary) throw StateError('Accès refusé');
    _reads = reads;
    loaded = true;

    if (!_current) return;

    await refreshOfficialPatients();
    await refreshOfficialRequests();

    if (!_current) return;

    _patientTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        unawaited(refreshOfficialPatients());
        unawaited(refreshOfficialRequests());
      },
    );
  }

  Future<void> refreshOfficialPatients() {
    if (!_current) return Future.value();
    return _patientPull ??= _loadOfficialPatients();
  }

  Future<void> _loadOfficialPatients() async {
    final epoch = _patientEpoch;

    try {
      final incoming = await _reads.transaction(() async {
        _reads.check(Role.secretary);
        final raw = await _reads.read('patients', () async => (await _fetchPatients!()) as Object);
        return _decodeOfficialPatients(raw);
      });
      if (!_current || epoch != _patientEpoch) return;
      patients
        ..clear()
        ..addAll(incoming);

      officialStatus = _reads.offline() ? 'Hors ligne • Dernière liste synchronisée' : '${incoming.length} patient(s) synchronisé(s).';

      debugPrint(
        'CC_SYNC patients=${incoming.length}',
      );
    } catch (_) {
      if (_current && epoch == _patientEpoch) {
        patients.clear();
        officialStatus = 'Synchronisation indisponible.';
        debugPrint('CC_SYNC patients_error');
      }
    } finally {
      _patientPull = null;
      if (_current) {
        notifyListeners();
        // Wait for a fresh snapshot after a creation or association mid-poll.
        if (epoch != _patientEpoch) await refreshOfficialPatients();
      }
    }
  }

  /// Cache administratif d'un compte déjà confirmé par le serveur.
  /// Aucun CIN, code, mot de passe ni opération de création en file.
  Future<void> rememberCreatedPatient({
    required String id,
    String? requestId,
    required String name,
    required String email,
    required bool Function() stillCurrent,
  }) async {
    if (!officialMode || !loaded || !stillCurrent()) {
      throw StateError('Cache administratif indisponible.');
    }

    final p = SecPatient(
      id,
      name,
      email,
      'Médecin rattaché',
      PatientState.pending,
      requestId: requestId,
      onboardingStatus: 'pending_identity',
    );
    _patientEpoch++;
    _patientEpoch++;
    if (!stillCurrent()) return;
    patients.removeWhere((existing) => existing.id == id);
    patients.add(p);
    notifyListeners();

    if (officialMode) {
      unawaited(refreshOfficialPatients());
    }
  }

}
