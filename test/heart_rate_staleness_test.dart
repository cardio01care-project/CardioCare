import 'dart:async';

import 'package:cardiocare/data/api.dart';
import 'package:cardiocare/data/heart_rate_source.dart';
import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/domain/analysis_engine.dart';
import 'package:cardiocare/domain/monitor_controller.dart';
import 'package:cardiocare/presentation/patient/home_screen.dart';
import 'package:cardiocare/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Watch implements HeartRateSource {
  final samples = StreamController<Reading>.broadcast(sync: true);
  final connection = StreamController<SourceStatus>.broadcast(sync: true);

  @override
  Stream<Reading> get readings => samples.stream;
  @override
  Stream<SourceStatus> get status => connection.stream;
  @override
  bool get isSimulation => true;
  @override
  int? get battery => null;
  @override
  Future<void> start() async => connection.add(SourceStatus.connected);
  @override
  Future<void> stop() async {
    await samples.close();
    await connection.close();
  }
}

class _Api implements CardioApi {
  final sent = <AlertDraft>[];
  final saved = <DateTime?>[];

  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> sendAlert(AlertDraft draft, {required bool simulated, String? id}) async {
    sent.add(draft);
  }

  @override
  Future<void> pushMeasurement(int bpm, bool simulated,
      {String? id, DateTime? measuredAt}) async {
    saved.add(measuredAt);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final start = DateTime(2026, 12, 20, 14, 32);
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));

  testWidgets('73 BPM expires at 30s, remains stale at 32s and recovers',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(410, 960);
    addTearDown(tester.view.reset);
    final clock = tester.binding.clock;
    final origin = clock.now();
    final watch = _Watch();
    final api = _Api();
    final monitor = MonitorController(api,
        clock: () => start.add(clock.now().difference(origin)));
    await monitor.useSource(watch, 'Montre');
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState(null)),
        ChangeNotifierProvider(create: (_) => monitor),
      ],
      child: const MaterialApp(home: Scaffold(body: HomeScreen())),
    ));
    watch.samples.add(Reading(start, 73));
    await tester.pump();
    watch.connection.add(SourceStatus.reconnecting);
    await tester.pump(const Duration(seconds: 29));
    expect(find.text('73'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(api.sent, isEmpty);

    void expectLost() {
      expect(find.text('Signal perdu'), findsOneWidget);
      expect(find.text('Dernière mesure : 14:32'), findsOneWidget);
      expect(find.text('73'), findsOneWidget);
      expect(
          find.ancestor(
            of: find.text('73'),
            matching:
                find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
          ),
          findsWidgets);
      expect(find.textContaining('Normal'), findsNothing);
      expect(find.textContaining('plage normale'), findsNothing);
      expect(find.text('Suivi en temps réel'), findsNothing);
    }

    await tester.pump(const Duration(seconds: 1));
    expectLost();
    await tester.pump(const Duration(seconds: 2));
    expectLost();
    expect(api.sent.single.type, 'signal_lost');
    expect(api.sent.single.durationS, 30);
    watch.connection.add(SourceStatus.connected);
    await tester.pump();
    expectLost();
    watch.samples.add(Reading(at(32), 76));
    await tester.pump();
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('76'), findsOneWidget);
    expect(find.text('73'), findsNothing);
    expect(find.text('Signal perdu'), findsNothing);
    expect(find.textContaining('Dernière mesure'), findsNothing);
    expect(monitor.smoothed, 76);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'measurement time drives expiry and storage despite delayed delivery',
      (tester) async {
    final clock = tester.binding.clock;
    final origin = clock.now();
    final watch = _Watch();
    final api = _Api();
    final monitor = MonitorController(api,
        clock: () => at(7).add(clock.now().difference(origin)));
    await monitor.useSource(watch, 'Montre');
    watch.samples.add(Reading(start, 73));
    await tester.pump(const Duration(seconds: 22));
    watch.samples.add(Reading(at(29), 0));
    watch.samples.add(Reading(start, 150));
    expect(monitor.signalLost, isFalse);
    expect(api.saved.single, start);
    await tester.pump(const Duration(seconds: 1));
    expect(monitor.signalLost, isTrue);
    expect(api.sent.single.type, 'signal_lost');
    expect(monitor.bpm, 73);
    await monitor.sos();
    expect(api.sent.last.bpm, isNull);
    monitor.dispose();
  });

  testWidgets(
      'a reading queued before the timer at exactly 30s starts a new window',
      (tester) async {
    final clock = tester.binding.clock;
    final origin = clock.now();
    final watch = _Watch();
    final api = _Api();
    final monitor = MonitorController(api,
        clock: () => start.add(clock.now().difference(origin)));
    await monitor.useSource(watch, 'Montre');
    Timer(const Duration(seconds: 30),
        () => watch.samples.add(Reading(at(30), 73)));
    watch.samples.add(Reading(start, 130));
    await tester.pump(const Duration(seconds: 30));
    expect(api.sent.single.type, 'signal_lost');
    expect(api.sent.single.bpm, isNull);
    expect(monitor.signalLost, isFalse);
    expect(monitor.smoothed, 73);
    expect(monitor.state, Severity.normal);
    monitor.dispose();
  });

  for (final seconds in [29, 30, 31]) {
    test('signal loss and sustained BPM use the same boundary at ${seconds}s',
        () {
      final engine = AnalysisEngine();
      engine.process(130, start);
      final lost = engine.checkSignal(at(seconds));
      expect(lost?.type, seconds == 29 ? null : 'signal_lost');
      final next = engine.process(130, at(seconds));
      expect(next.alert, isNull);
      expect(next.state, Severity.attention);
      final following = engine.process(130, at(seconds + 1));
      expect(following.alert?.type, seconds == 29 ? 'tachycardia' : null);
    });
  }

  test('stale packets cannot trigger or clear a BPM alert', () {
    final immediate =
        AnalysisEngine(thresholds: const Thresholds(minDurationS: 0));
    expect(immediate.process(130, start, now: at(30)).alert, isNull);
    final engine = AnalysisEngine();
    engine.process(130, start);
    engine.process(130, at(29));
    expect(engine.process(130, at(30)).alert?.type, 'tachycardia');
    final delayed = engine.process(70, at(31), now: at(61));
    expect(delayed.state, Severity.critical);
    expect(delayed.smoothed, isNull);
    expect(delayed.alert, isNull);
    expect(engine.signalLost(at(61)), isTrue);
    expect(engine.process(70, at(61)).state, Severity.normal);
  });
}
