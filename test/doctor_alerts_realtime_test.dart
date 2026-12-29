import 'dart:async';

import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/data/supabase_api.dart';
import 'package:cardiocare/domain/doctor_alerts_controller.dart';
import 'package:cardiocare/presentation/alert_tile.dart';
import 'package:cardiocare/presentation/doctor/alerts_screen.dart';
import 'package:cardiocare/presentation/doctor/dashboard_screen.dart';
import 'package:cardiocare/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Channel extends Fake implements RealtimeChannel {
  final filters = <PostgresChangeEvent, String>{};
  final events = <PostgresChangeEvent, void Function(PostgresChangePayload)>{};
  late void Function(RealtimeSubscribeStatus, Object?) status;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    List<PostgresChangeFilter>? filters,
    List<String>? select,
    required void Function(PostgresChangePayload) callback,
  }) {
    this.filters[event] = '$schema.$table:$filter';
    events[event] = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe(
      [void Function(RealtimeSubscribeStatus, Object?)? callback,
      Duration? timeout]) {
    status = callback!;
    return this;
  }

  void emit(PostgresChangeEvent event) {
    events[event]!(PostgresChangePayload(
      schema: 'public', table: 'alerts', eventType: event,
      commitTimestamp: DateTime.utc(2026), errors: null, oldRecord: const {},
      // The UI must ignore arbitrary row contents and load authorized data.
      newRecord: const {'id': 'payload-only', 'patient_id': 'other'},
    ));
  }
}

class _Client extends Fake implements SupabaseClient {
  final opened = <_Channel>[];
  final removed = <RealtimeChannel>[];

  @override
  RealtimeChannel channel(String name,
      {RealtimeChannelConfig opts = const RealtimeChannelConfig()}) {
    final channel = _Channel();
    opened.add(channel);
    return channel;
  }

  @override
  Future<String> removeChannel(RealtimeChannel channel) async {
    removed.add(channel);
    (channel as _Channel).status(RealtimeSubscribeStatus.closed, null);
    return 'ok';
  }
}

class _Api extends Fake implements SupabaseApi {
  @override
  final _Client client = _Client();
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  bool canWatchDoctorAlerts = true;
  var ids = {'p1'};
  List<AlertItem> rows = [];
  int reads = 0;
  Completer<void>? wait;

  @override
  Future<DoctorAlertSnapshot> doctorAlerts() async {
    reads++;
    final snapshot = DoctorAlertSnapshot(ids, rows);
    if (wait != null) await wait!.future;
    return snapshot;
  }
}

class _Doctor extends ChangeNotifier implements AppState {
  @override
  UserProfile get user =>
      const UserProfile(id: 'd1', role: Role.doctor, name: 'Dr. Sam');
  @override
  bool get isOfflineAuthorized => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AlertItem _alert(String id,
        {AlertStatus status = AlertStatus.sent,
        Severity severity = Severity.critical,
        String patient = 'p1',
        int minute = 0}) =>
    AlertItem(
        id: id,
        patientId: patient,
        patientName: 'Patient $id',
        type: 'sos',
        severity: severity,
        status: status,
        durationS: 0,
        at: DateTime(2026, 12, 20, 12, minute),
        syncRevision: status.index + 1);

Widget _app(_Api api,
        {bool visible = true, Widget child = const AlertsScreen()}) =>
    MultiProvider(
      key: ObjectKey(api),
      providers: [
        ChangeNotifierProvider<AppState>(create: (_) => _Doctor()),
        ChangeNotifierProvider(create: (_) => DoctorAlertsController(api)),
      ],
      child: MaterialApp(
          home: Scaffold(body: TickerMode(enabled: visible, child: child))),
    );

Future<void> _open(WidgetTester tester, _Api api,
    {Widget child = const AlertsScreen()}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(850, 1100);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api, child: child));
  await tester.pump();
}

void main() {
  const interval = DoctorAlertsController.refreshInterval;
  const retry = DoctorAlertsController.reconnectDelay;
  testWidgets(
      'open list refetches filtered INSERT and UPDATE, polling deduplicates and preserves priority',
      (tester) async {
    final api = _Api();
    await _open(tester, api);
    final channel = api.client.opened.single;
    expect(channel.filters, {
      PostgresChangeEvent.insert: 'public.alerts:patient_id=in.(p1)',
      PostgresChangeEvent.update: 'public.alerts:patient_id=in.(p1)',
    });
    expect(find.text('Aucune alerte.'), findsOneWidget);
    api.rows = [_alert('A'), _alert('unlinked', patient: 'other')];
    channel.emit(PostgresChangeEvent.insert);
    await tester.pump();
    expect(find.text('Patient A'), findsOneWidget);
    expect(find.text('Patient unlinked'), findsNothing);
    expect(find.text('Envoyée'), findsOneWidget);
    api.rows = [_alert('A', status: AlertStatus.seen), _alert('A')];
    channel.emit(PostgresChangeEvent.update);
    await tester.pump();
    expect(find.byType(AlertTile), findsOneWidget);
    expect(find.text('Vue'), findsOneWidget);
    expect(find.text('Envoyée'), findsNothing);
    final beforePoll = api.reads;
    api.rows = [
      ...api.rows,
      _alert('B', severity: Severity.attention, minute: 2),
      _alert('C', minute: 1),
      _alert('D', status: AlertStatus.handled, minute: 3)
    ];
    await tester.pump(interval);
    expect(api.reads, beforePoll + 1);
    expect(
        tester.widgetList<AlertTile>(find.byType(AlertTile)).map((w) => w.a.id),
        ['C', 'A', 'B', 'D']);
    expect(api.client.opened, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dashboard counter and recent rows follow the same snapshot',
      (tester) async {
    final api = _Api()..ids = {'p1', 'p2', 'p3'};
    await _open(tester, api, child: DashboardScreen(onNavigate: (_) {}));
    final channel = api.client.opened.single;
    api.rows = [_alert('A'), _alert('A')];
    channel.emit(PostgresChangeEvent.insert);
    await tester.pumpAndSettle();
    expect(find.byType(AlertTile), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    api.rows = [_alert('A', status: AlertStatus.handled)];
    channel.emit(PostgresChangeEvent.update);
    await tester.pumpAndSettle();
    expect(find.text('Traitée'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final state in [
    RealtimeSubscribeStatus.channelError,
    RealtimeSubscribeStatus.closed,
    RealtimeSubscribeStatus.timedOut
  ]) {
    testWidgets(
        '$state refetches immediately, rejoins once and refetches on subscription',
        (tester) async {
      final api = _Api();
      await _open(tester, api);
      final old = api.client.opened.single;
      final before = api.reads;
      old.status(state, null);
      expect(api.reads, before + 1);
      await tester.pump();
      expect(api.client.removed, [old]);
      await tester.pump(retry);
      expect(api.client.opened, hasLength(2));
      old.emit(PostgresChangeEvent.update);
      expect(api.reads, before + 1);
      api.rows = [_alert('recovered')];
      api.client.opened.last.status(RealtimeSubscribeStatus.subscribed, null);
      await tester.pumpAndSettle();
      expect(find.text('Patient recovered'), findsOneWidget);
      expect(api.reads, before + 2);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'background and hidden tabs stop work, resume refetches, dispose cancels timers',
      (tester) async {
    final api = _Api();
    await _open(tester, api);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(interval);
    expect(api.reads, 1);
    expect(api.client.removed, hasLength(1));
    api.rows = [_alert('resumed')];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Patient resumed'), findsOneWidget);
    expect(api.reads, 2);
    await tester.pumpWidget(_app(api, visible: false));
    await tester.pump(interval);
    expect(api.reads, 2);
    expect(api.client.removed, hasLength(2));
    await tester.pumpWidget(_app(api));
    await tester.pump();
    expect(api.client.opened, hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
    final last = api.reads;
    await tester.pump(interval * 2);
    expect(api.reads, last);
    expect(api.client.removed, api.client.opened);
  });

  testWidgets(
      'roster change replaces the filter and account switch rejects late events and results',
      (tester) async {
    final first = _Api()..rows = [_alert('old')];
    await _open(tester, first);
    first.ids = {'p2'};
    await tester.pump(interval);
    expect(find.text('Patient old'), findsNothing);
    expect(first.client.opened.last.filters.values.first,
        'public.alerts:patient_id=in.(p2)');
    final previous = first.client.opened.last;
    first.wait = Completer<void>();
    previous.status(RealtimeSubscribeStatus.channelError, null);
    final second = _Api()..rows = [_alert('new')];
    await tester.pumpWidget(_app(second));
    first.wait!.complete();
    previous.emit(PostgresChangeEvent.insert);
    await tester.pump(retry);
    expect(first.client.opened, hasLength(2));
    expect(first.client.removed, first.client.opened);
    expect(second.client.opened, hasLength(1));
    expect(find.text('Patient new'), findsOneWidget);
    expect(find.text('Patient old'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an event during refetch causes one follow-up read',
      (tester) async {
    final api = _Api();
    await _open(tester, api);
    api.wait = Completer<void>();
    final channel = api.client.opened.single;
    channel.emit(PostgresChangeEvent.insert);
    api.rows = [_alert('latest')];
    channel.emit(PostgresChangeEvent.update);
    channel.emit(PostgresChangeEvent.update);
    expect(api.reads, 2);
    api.wait!.complete();
    await tester.pump();
    expect(api.reads, 3);
    expect(find.text('Patient latest'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
