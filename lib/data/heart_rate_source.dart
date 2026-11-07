import 'dart:async';
import 'dart:math';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

enum SourceStatus { idle, connecting, connected, reconnecting }
enum Scenario { normal, effort, bradycardia, tachycardia }

String scenarioLabel(Scenario s) => switch (s) {
      Scenario.normal => 'Normal',
      Scenario.effort => 'Effort',
      Scenario.bradycardia => 'Bradycardie',
      Scenario.tachycardia => 'Tachycardie',
    };

abstract class HeartRateSource {
  Stream<int> get bpm;
  Stream<SourceStatus> get status;
  bool get isSimulation;
  int? get battery;
  Future<void> start();
  Future<void> stop();
}

class MockHeartRateSource implements HeartRateSource {
  MockHeartRateSource(Scenario s) : _scenario = s;
  Scenario _scenario;
  set scenario(Scenario s) {
    _scenario = s;
    _tick = 0;
  }

  final _bpm = StreamController<int>.broadcast();
  final _st = StreamController<SourceStatus>.broadcast();
  final _rnd = Random();
  Timer? _t;
  int _tick = 0;

  @override
  Stream<int> get bpm => _bpm.stream;
  @override
  Stream<SourceStatus> get status => _st.stream;
  @override
  bool get isSimulation => true;
  @override
  int? get battery => null;

  int _value() {
    final t = _tick++;
    if (_rnd.nextInt(90) == 0) return 0;
    final base = switch (_scenario) {
      Scenario.normal => 72.0,
      Scenario.effort => 75 + min(60, t * 0.7),
      Scenario.bradycardia => 42.0,
      Scenario.tachycardia => 135.0,
    };
    return (base + _rnd.nextInt(5) - 2).round();
  }

  @override
  Future<void> start() async {
    _st.add(SourceStatus.connected);
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _bpm.add(_value()));
  }

  @override
  Future<void> stop() async {
    _t?.cancel();
    await _bpm.close();
    await _st.close();
  }
}

class BleHeartRateSource implements HeartRateSource {
  BleHeartRateSource(this.device);
  final BluetoothDevice device;
  final _bpm = StreamController<int>.broadcast();
  final _st = StreamController<SourceStatus>.broadcast();
  StreamSubscription<BluetoothConnectionState>? _conn;
  StreamSubscription<List<int>>? _ch;
  bool _stopping = false, _busy = false;
  int? _battery;

  @override
  Stream<int> get bpm => _bpm.stream;
  @override
  Stream<SourceStatus> get status => _st.stream;
  @override
  bool get isSimulation => false;
  @override
  int? get battery => _battery;

  @override
  Future<void> start() async {
    _stopping = false;
    _busy = true;
    _st.add(SourceStatus.connecting);
    _conn = device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected && !_stopping) {
        _st.add(SourceStatus.reconnecting);
        _reconnect();
      }
    });
    try {
      await _connect();
      _busy = false;
    } catch (_) {
      _busy = false;
      _st.add(SourceStatus.reconnecting);
      _reconnect();
    }
  }

  Future<void> _connect() async {
    await device.connect(timeout: const Duration(seconds: 12));
    final services = await device.discoverServices();
    var found = false;
    for (final s in services) {
      if (s.serviceUuid == Guid('180D')) {
        for (final c in s.characteristics) {
          if (c.characteristicUuid == Guid('2A37')) {
            await _ch?.cancel();
            _ch = c.lastValueStream.listen(_parse);
            await c.setNotifyValue(true);
            found = true;
          }
        }
      } else if (s.serviceUuid == Guid('180F')) {
        for (final c in s.characteristics) {
          if (c.characteristicUuid == Guid('2A19')) {
            try {
              final v = await c.read();
              if (v.isNotEmpty) _battery = v.first;
            } catch (_) {}
          }
        }
      }
    }
    if (!found) throw Exception('Service Heart Rate (0x180D) introuvable');
    _st.add(SourceStatus.connected);
  }

  Future<void> _reconnect() async {
    if (_busy) return;
    _busy = true;
    while (!_stopping) {
      try {
        await _connect();
        break;
      } catch (_) {
        await Future.delayed(const Duration(seconds: 3));
      }
    }
    _busy = false;
  }

  void _parse(List<int> d) {
    if (d.length < 2 || _bpm.isClosed) return;
    final v = (d[0] & 1) == 0 ? d[1] : (d.length > 2 ? d[1] | (d[2] << 8) : d[1]);
    _bpm.add(v);
  }

  @override
  Future<void> stop() async {
    _stopping = true;
    await _conn?.cancel();
    await _ch?.cancel();
    try {
      await device.disconnect();
    } catch (_) {}
    await _bpm.close();
    await _st.close();
  }
}
