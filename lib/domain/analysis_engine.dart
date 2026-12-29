import 'dart:collection';
import '../data/models.dart';


class AlertDraft {
  final String type, severityName, rule;
  final int? bpm;
  final int durationS, low, high;
  const AlertDraft({required this.type, required this.severityName, required this.rule, this.bpm,
      required this.durationS, required this.low, required this.high});
  Severity get severity => severityName == 'critical' ? Severity.critical : Severity.attention;
  String get label => alertTypeLabel(type);
}

class EngineResult {
  final Severity state;
  final double? smoothed;
  final bool valid;
  final AlertDraft? alert;
  const EngineResult(this.state, this.smoothed, this.valid, this.alert);
}

class AnalysisEngine {
  AnalysisEngine({this.thresholds = const Thresholds(), this.windowSize = 5,
      this.antiSpam = const Duration(minutes: 2)});

  static const signalLostAfter = Duration(seconds: 30);
  Thresholds thresholds;
  final int windowSize;
  final Duration antiSpam;
  final Queue<int> _w = Queue<int>();
  DateTime? _lastValid, _breachStart;
  String? _breachType;
  double? _smoothed;
  Severity _state = Severity.normal;
  final Map<String, DateTime> _lastAlert = {};

  static bool isValid(int bpm) => bpm > 0 && bpm <= 250; // F17

  DateTime? get lastMeasurementAt => _lastValid;

  bool signalLost(DateTime now) {
    final last = _lastValid;
    return last != null && now.difference(last) >= signalLostAfter;
  }

  void reset() {
    _w.clear();
    _lastValid = null;
    _breachStart = null;
    _breachType = null;
    _smoothed = null;
    _state = Severity.normal;
    _lastAlert.clear();
  }

  bool _canAlert(String type, DateTime now) {
    final last = _lastAlert[type];
    if (last != null && now.difference(last) < antiSpam) return false; // F25
    _lastAlert[type] = now;
    return true;
  }

  EngineResult process(int bpm, DateTime measuredAt, {DateTime? now}) {
    final checkedAt = now ?? measuredAt;
    final last = _lastValid;
    if (!isValid(bpm) || measuredAt.isAfter(checkedAt) ||
        (last != null && !measuredAt.isAfter(last))) {
      return EngineResult(_state, _smoothed, false, null);
    }
    final interrupted = signalLost(checkedAt);
    _lastValid = measuredAt;
    // A delayed sample can be displayed as history, never used for alert decisions.
    if (signalLost(checkedAt)) return EngineResult(_state, null, true, null);
    if (interrupted) {
      _w.clear();
      _breachStart = null;
      _breachType = null;
    }
    _w.addLast(bpm);
    while (_w.length > windowSize) {
      _w.removeFirst();
    }
    final s = _w.reduce((a, b) => a + b) / _w.length; // F18
    _smoothed = s;
    final type = s < thresholds.low ? 'bradycardia' : (s > thresholds.high ? 'tachycardia' : null);
    AlertDraft? alert;
    if (type == null) {
      _breachStart = null;
      _breachType = null;
      _state = Severity.normal;
    } else {
      if (type != _breachType) {
        _breachType = type;
        _breachStart = measuredAt;
      }
      final dur = measuredAt.difference(_breachStart!).inSeconds;
      if (dur >= thresholds.minDurationS) {
        _state = Severity.critical;
        if (_canAlert(type, measuredAt)) {
          final rule = type == 'bradycardia'
              ? 'bpm_lissé < ${thresholds.low} pendant >= ${thresholds.minDurationS}s'
              : 'bpm_lissé > ${thresholds.high} pendant >= ${thresholds.minDurationS}s';
          alert = AlertDraft(type: type, severityName: 'critical', rule: rule, bpm: s.round(),
              durationS: dur, low: thresholds.low, high: thresholds.high);
        }
      } else {
        _state = Severity.attention;
      }
    }
    return EngineResult(_state, s, true, alert);
  }


  AlertDraft? checkSignal(DateTime now) {
    if (!signalLost(now)) return null;
    if (!_canAlert('signal_lost', now)) return null;
    return AlertDraft(type: 'signal_lost', severityName: 'attention',
        rule: 'aucune mesure valide pendant >= ${signalLostAfter.inSeconds}s',
        durationS: now.difference(_lastValid!).inSeconds, low: thresholds.low, high: thresholds.high);
  }

  AlertDraft sos(int? bpm) => AlertDraft(type: 'sos', severityName: 'critical', rule: 'bouton SOS manuel',
      bpm: bpm, durationS: 0, low: thresholds.low, high: thresholds.high);
}
