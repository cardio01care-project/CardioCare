import 'dart:async';
import 'package:flutter/foundation.dart';
import '../data/api.dart';
import '../data/heart_rate_source.dart';
import '../data/models.dart';
import 'analysis_engine.dart';

class AlertEvent {
  final AlertDraft draft;
  final bool sent;
  const AlertEvent(this.draft, this.sent);
}

class MonitorController extends ChangeNotifier {
  MonitorController(this.api) {
    api.changes.listen((_) => init());
  }
  final CardioApi api;
  final engine = AnalysisEngine();
  HeartRateSource? _src;
  StreamSubscription<int>? _b;
  StreamSubscription<SourceStatus>? _s;
  Timer? _timer;
  final List<int> series = [];
  final List<int> _buf = [];
  final List<AlertDraft> _retry = [];
  final _events = StreamController<AlertEvent>.broadcast();
  Stream<AlertEvent> get events => _events.stream;

  int? bpm;
  double? smoothed;
  Severity state = Severity.normal;
  SourceStatus status = SourceStatus.idle;
  String sourceName = '';
  Scenario scenario = Scenario.normal;
  bool _disposed = false;

  bool get running => _src != null;
  bool get simulating => _src?.isSimulation ?? false;
  int? get battery => _src?.battery;
  Thresholds get thresholds => engine.thresholds;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    try {
      engine.thresholds = await api.myThresholds();
    } catch (_) {}
    _notify();
  }

  Future<void> useSource(HeartRateSource s, String name) async {
    await stop();
    _src = s;
    sourceName = name;
    engine.reset();
    _b = s.bpm.listen(_onBpm);
    _s = s.status.listen((v) {
      status = v;
      _notify();
    });
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
    await s.start();
    _notify();
  }

  Future<void> startSimulation(Scenario sc) async {
    scenario = sc;
    final s = _src;
    if (s is MockHeartRateSource) {
      s.scenario = sc;
      _notify();
      return;
    }
    await useSource(MockHeartRateSource(sc), 'Mode simulation');
  }

  Future<void> stop() async {
    _timer?.cancel();
    await _b?.cancel();
    await _s?.cancel();
    final s = _src;
    _src = null;
    await s?.stop();
    status = SourceStatus.idle;
    bpm = null;
    smoothed = null;
    state = Severity.normal;
    series.clear();
    _buf.clear();
    _notify();
  }

  void _onBpm(int v) {
    final r = engine.process(v, DateTime.now());
    if (!r.valid) return; // valeur aberrante ignorée
    bpm = v;
    smoothed = r.smoothed;
    state = r.state;
    series.add(v);
    if (series.length > 180) series.removeAt(0);
    _buf.add(v);
    _notify(); // affichage immédiat (NF1)
    if (r.alert != null) _emit(r.alert!);
  }

  void _tick() {
    if (_buf.isNotEmpty) {
      final avg = (_buf.reduce((a, b) => a + b) / _buf.length).round();
      _buf.clear();
      api.pushMeasurement(avg, simulating).catchError((_) {});
    }
    final sig = engine.checkSignal(DateTime.now());
    if (sig != null) _emit(sig);
    _flushRetry();
  }

  Future<void> _flushRetry() async {
    for (final d in List.of(_retry)) {
      try {
        await api.sendAlert(d, simulated: simulating);
        _retry.remove(d);
      } catch (_) {}
    }
  }

  Future<void> sos() => _emit(engine.sos(bpm));

  Future<void> _emit(AlertDraft d) async {
    var ok = true;
    try {
      await api.sendAlert(d, simulated: simulating);
    } catch (_) {
      ok = false;
      _retry.add(d); 
    }
    if (!_events.isClosed) _events.add(AlertEvent(d, ok));
  }

  @override
  void dispose() {
    _disposed = true;
    _events.close();
    super.dispose();
  }
}
