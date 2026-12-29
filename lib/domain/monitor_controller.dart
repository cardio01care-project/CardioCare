import 'dart:async';
import 'dart:collection';
import 'package:uuid/uuid.dart';
import 'package:flutter/foundation.dart';
import '../data/api.dart';
import '../data/heart_rate_source.dart';
import '../data/models.dart';
import 'analysis_engine.dart';

class AlertEvent {
  final AlertDraft draft;
  final bool sent;
  final String id;
  const AlertEvent(this.draft, this.sent, this.id);
}

class _MeasurementBatch {
  const _MeasurementBatch(this.id, this.bpm, this.simulated, this.at);
  final String id;
  final int bpm;
  final bool simulated;
  final DateTime at;
}

class MonitorController extends ChangeNotifier {
  MonitorController(this.api, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now {
    _apiChanges = api.changes.listen((_) => init());
  }
  final CardioApi api;
  final DateTime Function() _clock;
  final engine = AnalysisEngine();
  HeartRateSource? _src;
  StreamSubscription<Reading>? _b;
  StreamSubscription<SourceStatus>? _s;
  Timer? _timer;
  Timer? _signalTimer;
  Timer? _measurementRetry;
  StreamSubscription<void>? _apiChanges;
  Future<void>? _measurementWrite;
  final _pendingMeasurements = Queue<_MeasurementBatch>();
  static const _maxPendingMeasurements = 120;
  final _uuid = const Uuid();
  bool measurementStorageError = false;
  int droppedMeasurementCount = 0;
  int get unsavedMeasurementCount => _pendingMeasurements.length;
  final List<int> series = [];
  final List<Reading> _buf = [];
  final List<({String id, AlertDraft draft})> _retry = [];
  final _events = StreamController<AlertEvent>.broadcast();
  Stream<AlertEvent> get events => _events.stream;

  int? bpm;
  double? smoothed;
  Severity state = Severity.normal;
  SourceStatus status = SourceStatus.idle;
  String sourceName = '';
  bool _disposed = false;

  bool get running => _src != null;
  DateTime? get lastMeasurementAt => engine.lastMeasurementAt;
  bool get signalLost => engine.signalLost(_clock());
  bool get simulating => _src?.isSimulation ?? false;
  int? get battery => _src?.battery;
  Thresholds get thresholds => engine.thresholds;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> init() async {
    if (_disposed) return;
    try {
      engine.thresholds = await api.myThresholds();
    } catch (_) {}
    _notify();
  }

  Future<void> useSource(HeartRateSource s, String name) async {
    await stop();
    if (_disposed) return;
    _src = s;
    sourceName = name;
    _b = s.readings.listen((reading) {
      if (!_disposed && identical(_src, s)) _onReading(reading);
    });
    _s = s.status.listen((v) {
      if (_disposed || !identical(_src, s)) return;
      status = v;
      _notify();
    });
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
    await s.start();
    if (!_disposed && identical(_src, s)) _notify();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _signalTimer?.cancel();
    _signalTimer = null;
    final s = _src;
    final wasSimulated = s?.isSimulation ?? false;
    _src = null;
    await _b?.cancel();
    await _s?.cancel();
    _sealMeasurement(wasSimulated);
    await _drainMeasurements();
    if (!_disposed && !measurementStorageError &&
        _pendingMeasurements.isNotEmpty) {
      await _drainMeasurements();
    }
    await s?.stop();
    engine.reset();
    status = SourceStatus.idle;
    bpm = null;
    smoothed = null;
    state = Severity.normal;
    series.clear();
    _notify();
  }

  void _onReading(Reading reading) {
    final now = _clock();
    // A notification can be queued ahead of the timer at the same deadline.
    if (_signalTimer != null && engine.signalLost(now)) {
      _updateSignalDeadline(now);
    }
    final v = reading.bpm;
    final r = engine.process(v, reading.at, now: now);
    if (!r.valid) return; // valeur aberrante ignorée
    bpm = v;
    smoothed = r.smoothed;
    if (engine.signalLost(now)) {
      _notify();
      return;
    }
    _updateSignalDeadline(now);
    state = r.state;
    series.add(v);
    if (series.length > 180) series.removeAt(0);
    _buf.add(reading);
    _notify(); // affichage immédiat (NF1)
    if (r.alert != null) _emit(r.alert!);
  }

  void _updateSignalDeadline(DateTime now) {
    if (_disposed || _src == null) return;
    _signalTimer?.cancel();
    _signalTimer = null;
    if (!engine.signalLost(now)) {
      final due = lastMeasurementAt!.add(AnalysisEngine.signalLostAfter);
      _signalTimer = Timer(
          due.difference(now), () => _updateSignalDeadline(_clock()));
      return;
    }
    final alert = engine.checkSignal(now);
    _notify();
    if (alert != null) _emit(alert);
  }

  void _sealMeasurement(bool simulated) {
    if (_buf.isEmpty || _disposed) return;
    final avg = (_buf.fold<int>(0, (sum, r) => sum + r.bpm) / _buf.length).round();
    if (_pendingMeasurements.length >= _maxPendingMeasurements) {
      // Mémoire bornée si le disque reste indisponible. Perte signalée,
      // jamais présentée comme une sauvegarde réussie.
      droppedMeasurementCount++;
      measurementStorageError = true;
    } else {
      _pendingMeasurements.add(
        _MeasurementBatch(_uuid.v4(), avg, simulated, _buf.last.at),
      );
    }
    _buf.clear();
    _notify();
  }

  Future<void> _drainMeasurements() {
    if (_disposed) return Future<void>.value();
    return _measurementWrite ??= _writeMeasurements().whenComplete(() {
      _measurementWrite = null;
    });
  }

  Future<void> _writeMeasurements() async {
    _measurementRetry?.cancel();
    while (!_disposed && _pendingMeasurements.isNotEmpty) {
      final batch = _pendingMeasurements.first;
      try {
        // Le même UUID et le même instant sont réutilisés lors du retry.
        await api.pushMeasurement(batch.bpm, batch.simulated,
            id: batch.id, measuredAt: batch.at);
        _pendingMeasurements.removeFirst();
        measurementStorageError = false;
        _notify();
      } catch (_) {
        measurementStorageError = true;
        _notify();
        if (!_disposed) {
          _measurementRetry = Timer(const Duration(seconds: 5), () {
            unawaited(_drainMeasurements());
          });
        }
        return;
      }
    }
  }

  void _tick() {
    if (_disposed || _src == null) return;
    _sealMeasurement(simulating);
    unawaited(_drainMeasurements());
    _flushRetry();
  }

  Future<void> _flushRetry() async {
    for (final d in List.of(_retry)) {
      if (_disposed) return;
      try {
        await api.sendAlert(d.draft, simulated: simulating, id: d.id);
        _retry.remove(d);
      } catch (_) {}
    }
  }

  Future<void> sos() => _emit(engine.sos(signalLost ? null : bpm));

  Future<void> _emit(AlertDraft d) async {
    if (_disposed) return;
    var ok = true;
    final id = _uuid.v4();
    try {
      await api.sendAlert(d, simulated: simulating, id: id);
    } catch (_) {
      ok = false;
      _retry.add((id: id, draft: d));
    }
    if (!_events.isClosed) _events.add(AlertEvent(d, ok, id));
  }

  Future<void> _releaseSource(HeartRateSource? source) async {
    try {
      await _b?.cancel();
      await _s?.cancel();
      await source?.stop();
    } catch (_) {
      debugPrint('CardioCare : arrêt du capteur incomplet.');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _signalTimer?.cancel();
    _measurementRetry?.cancel();
    _apiChanges?.cancel();
    final source = _src;
    _src = null;
    unawaited(_releaseSource(source));
    _events.close();
    super.dispose();
  }
}
