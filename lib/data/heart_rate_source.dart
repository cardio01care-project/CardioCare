import 'dart:async';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'models.dart';

enum SourceStatus { idle, connecting, connected, reconnecting }
abstract class HeartRateSource {
  Stream<Reading> get readings;
  Stream<SourceStatus> get status;
  bool get isSimulation;
  int? get battery;
  Future<void> start();
  Future<void> stop();
}

class BleHeartRateSource implements HeartRateSource {
  BleHeartRateSource(this.device);
  final BluetoothDevice device;
  final _readings = StreamController<Reading>.broadcast();
  final _st = StreamController<SourceStatus>.broadcast();
  StreamSubscription<BluetoothConnectionState>? _conn;
  StreamSubscription<List<int>>? _ch;
  bool _stopping = false, _busy = false;
  int? _battery;

  @override
  Stream<Reading> get readings => _readings.stream;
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
            // lastValueStream replays the cached BPM on reconnect.
            _ch = c.onValueReceived.listen(_parse);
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
    if (d.length < 2 || _readings.isClosed) return;
    final wide = (d[0] & 1) != 0;
    if (wide && d.length < 3) return;
    final v = wide ? d[1] | (d[2] << 8) : d[1];
    // Standard BLE 0x2A37 has no watch timestamp. Stamp live captures once here.
    _readings.add(Reading(DateTime.now(), v, Provenance.real));
  }

  @override
  Future<void> stop() async {
    _stopping = true;
    await _conn?.cancel();
    await _ch?.cancel();
    try {
      await device.disconnect();
    } catch (_) {}
    await _readings.close();
    await _st.close();
  }
}
