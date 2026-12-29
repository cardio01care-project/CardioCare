import 'dart:async';

import 'package:cardiocare/data/local/authorized_reads.dart';
import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/data/secretary_store.dart';
import 'package:cardiocare/presentation/secretary/association_requests_screen.dart';
import 'package:cardiocare/presentation/secretary/patients_list_screen.dart';
import 'package:cardiocare/presentation/secretary/secretary_dashboard.dart';
import 'package:cardiocare/presentation/secretary/send_code_screen.dart';
import 'package:cardiocare/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _actor = 'assistant';
const _request = 'cc150018-0001-4000-8000-000000000001';
String _id(int n) => 'cc150018-0000-4000-8000-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _patient(int n, String status, {String? request}) => {
      'patient_id': _id(n),
      'request_id': request,
      'full_name': 'Fixture $n',
      'email': 'roster-$n@example.invalid',
      'onboarding_status': status,
      'expires_at': null,
    };

Map<String, Object?> _pending(int n) => {
      'request_id': _request,
      'patient_id': _id(n),
      'patient_name': 'Fixture $n',
      'verified_at': '2026-12-15T10:00:00Z',
      'status': 'pending',
    };

class _Reads extends Fake implements AuthorizedReads {
  @override
  String get user => _actor;
  @override
  Role get role => Role.secretary;
  @override
  bool Function() get offline => () => false;
  @override
  void check([Role? expected]) => expect(expected, Role.secretary);
  @override
  Future<T> transaction<T>(Future<T> Function() work) => work();
  @override
  Future<Object> read(String slot, Future<Object> Function() fetch) => fetch();
}

class _Assistant extends ChangeNotifier implements AppState {
  @override
  UserProfile get user =>
      const UserProfile(id: _actor, name: 'Assistant', role: Role.secretary);
  @override
  int get permissionsVersion => 1;
  @override
  int get authorizedGeneration => 1;
  @override
  bool get isOfflineAuthorized => false;
  @override
  Future<bool> canSync(String id, int version) async =>
      id == _actor && version == permissionsVersion;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User extends Fake implements User {
  @override
  String get id => _actor;
}

class _Auth extends Fake implements GoTrueClient {
  @override
  User get currentUser => _User();
}

class _Success<T> extends Fake implements PostgrestFilterBuilder<T> {
  @override
  Future<T> timeout(Duration timeLimit, {FutureOr<T> Function()? onTimeout}) =>
      Future<T>.value();
}

class _Client extends Fake implements SupabaseClient {
  _Client(this.confirm);
  final VoidCallback confirm;

  @override
  GoTrueClient get auth => _Auth();

  @override
  PostgrestFilterBuilder<T> rpc<T>(String fn,
      {Map<String, dynamic>? params, get = false}) {
    expect(fn, 'cardio_associate_patient');
    expect(params, {'p_patient_id': _id(1), 'p_consent_confirmed': true});
    confirm();
    return _Success<T>();
  }
}

Future<SecretaryStore> _start(
  Future<Object?> Function() patients, {
  Future<Object?> Function()? requests,
  Future<void> Function(String)? approve,
}) async {
  final store = SecretaryStore(userId: _actor);
  await store.startOfficialPatients(
    reads: _Reads(),
    current: () => true,
    offline: () => false,
    fetch: patients,
    fetchRequests: requests ?? () async => [],
    approveRequest: approve ?? (_) async => fail('Unexpected approval'),
  );
  return store;
}

Widget _app(SecretaryStore store, Widget screen, {SupabaseClient? client}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SecretaryStore>(create: (_) => store),
        ChangeNotifierProvider<AppState>(create: (_) => _Assistant()),
        Provider<SupabaseClient?>.value(value: client),
      ],
      child: MaterialApp(home: Scaffold(body: screen)),
    );

void main() {
  testWidgets(
      'Accueil et filtres incluent les patients du médecin sans dossier',
      (tester) async {
    final store = await _start(() async => [
          _patient(1, 'pending_identity', request: _request),
          _patient(2, 'active'),
          _patient(3, 'active'),
        ]);
    await tester
        .pumpWidget(_app(store, SecretaryDashboard(onNavigate: (_) {})));
    expect(find.text('Patients enregistrés'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.pumpWidget(_app(store, const SecretaryPatientsScreen()));
    expect(find.text('Associé'), findsNWidgets(2));
    expect(find.text('En attente'), findsNWidgets(2)); // Filtre et badge.
    await tester.tap(find.text('Associés'));
    await tester.pumpAndSettle();
    expect(find.text('Fixture 1'), findsNothing);
    expect(find.text('Fixture 2'), findsOneWidget);
    expect(find.text('roster-3@example.invalid'), findsOneWidget);
    expect(find.text('Médecin rattaché'), findsNothing);
    await tester.tap(find.text('En attente'));
    await tester.pumpAndSettle();
    expect(find.text('Fixture 1'), findsOneWidget);
    expect(find.text('Fixture 2'), findsNothing);
  });

  testWidgets('Lecture seule même si une ancienne demande reste en cache',
      (tester) async {
    final store = await _start(
      () async => [_patient(2, 'active'), _patient(3, 'active')],
      requests: () async => [_pending(2)],
    );
    expect(store.canApproveOfficial, isTrue);
    expect(await store.approveOfficialRequest(store.requests.single), isFalse);
    await tester.pumpWidget(_app(store, const AssociationRequestsScreen()));
    expect(find.text('Associer au médecin'), findsNothing);
    await tester.pumpWidget(_app(store, const SendCodeScreen()));
    expect(find.text('Aucun dossier à rééditer.'), findsOneWidget);
    expect(find.text('Envoyer'), findsNothing);
  });

  testWidgets('Le sélecteur de code propose uniquement le dossier éligible',
      (tester) async {
    final store = await _start(() async => [
          _patient(1, 'pending_identity', request: _request),
          _patient(2, 'active'),
          _patient(3, 'activated', request: _id(30)),
          _patient(4, 'expired'),
        ]);
    await tester.pumpWidget(_app(store, const SendCodeScreen()));
    await tester.enterText(find.byType(TextField), 'Fixture');
    await tester.pumpAndSettle();
    expect(find.text('Fixture 1'), findsOneWidget);
    for (final n in [2, 3, 4]) {
      expect(find.text('Fixture $n'), findsNothing);
    }
  });

  testWidgets('Après consentement le badge change sans attendre le minuteur',
      (tester) async {
    var linked = false;
    var reads = 0;
    final client = _Client(() => linked = true);
    final store = await _start(() async {
      reads++;
      return [_patient(1, linked ? 'active' : 'activated', request: _request)];
    }, requests: () async => linked ? [] : [_pending(1)]);
    expect(store.patients.single.state, PatientState.pending);
    await tester.pumpWidget(
        _app(store, const AssociationRequestsScreen(), client: client));
    await tester.tap(find.text('Associer au médecin'));
    await tester.pumpAndSettle();
    expect(linked, isFalse);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Associer'));
    await tester.pumpAndSettle();
    expect(linked, isTrue);
    expect(reads, 2);
    expect(store.requests, isEmpty);
    expect(store.patients.single.state, PatientState.associated);
    await tester.pumpWidget(_app(store, const SecretaryPatientsScreen()));
    expect(find.text('Associé'), findsOneWidget);
  });

  test('Une lecture commencée avant validation ne rétablit pas En attente',
      () async {
    final previous = Completer<Object>();
    var reads = 0;
    final store = await _start(() async {
      reads++;
      if (reads == 2) return previous.future;
      return [
        _patient(1, reads == 1 ? 'activated' : 'active', request: _request)
      ];
    });
    addTearDown(store.dispose);
    final poll = store.refreshOfficialPatients();
    final confirmed = store.refreshAfterAssociation();
    previous.complete([_patient(1, 'activated', request: _request)]);
    await confirmed;
    expect(reads, 3);
    expect(store.patients.single.state, PatientState.associated);
    await poll;
    expect(store.patients.single.state, PatientState.associated);
  });

  test('Une demande ancienne sans patient_id reste réservée à son créateur',
      () async {
    var approved = false;
    final store = await _start(
      () async => [
        _patient(1, approved ? 'approved' : 'verified', request: _request),
        _patient(2, 'active'),
      ],
      requests: () async => approved
          ? []
          : [
              {..._pending(1), 'patient_id': null}
            ],
      approve: (id) async {
        expect(id, _request);
        approved = true;
      },
    );
    addTearDown(store.dispose);
    expect(await store.approveOfficialRequest(store.requests.single), isTrue);
    expect(store.requests, isEmpty);
    expect(store.patients.first.onboardingStatus, 'approved');
    expect(store.patients.first.state, PatientState.pending);
    expect(store.patients.last.state, PatientState.associated);
  });
}
