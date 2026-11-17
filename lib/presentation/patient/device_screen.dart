import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/heart_rate_source.dart';
import '../../domain/monitor_controller.dart';

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});
  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  bool _sim = false, _asked = false, _scanning = false, _allDevices = true;
  StreamSubscription<List<ScanResult>>? _scanSub;
  Scenario _scenario = Scenario.normal;
  ScanResult? _selected;
  List<ScanResult> _results = [];
  String? _error;

  Future<void> _scan() async {
    setState(() { _error = null; _asked = true; _scanning = true; _results = []; _selected = null; });
    try {
      final res = await [Permission.bluetoothScan, Permission.bluetoothConnect, Permission.locationWhenInUse].request();
      final okBle = (res[Permission.bluetoothScan]?.isGranted ?? false) && (res[Permission.bluetoothConnect]?.isGranted ?? false);
      final okLoc = res[Permission.locationWhenInUse]?.isGranted ?? false;
      if (!okBle && !okLoc) throw Exception('Permission Bluetooth refusée. Activez-la dans les réglages du téléphone.');
      if (await FlutterBluePlus.adapterState.first != BluetoothAdapterState.on) {
        try { await FlutterBluePlus.turnOn(); } catch (_) {}
      }
      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.scanResults.listen((r) {
        // Appareils avec un nom d'abord, puis le signal le plus fort.
        final list = r.where((e) => e.device.platformName.isNotEmpty || e.advertisementData.serviceUuids.contains(Guid('180D'))).toList()
          ..sort((a, b) => b.rssi.compareTo(a.rssi));
        if (mounted) setState(() => _results = list);
      });
      // Beaucoup de montres (ex. BTALK LITE) ont le service Heart Rate (0x180D)
      // mais ne l'annoncent pas : sans filtre, on les voit quand même.
      await FlutterBluePlus.startScan(
          withServices: _allDevices ? const [] : [Guid('180D')], timeout: const Duration(seconds: 12));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    super.dispose();
  }

  Future<void> _connect() async {
    final m = context.read<MonitorController>();
    if (_sim) {
      await m.startSimulation(_scenario);
    } else if (_selected != null) {
      final d = _selected!.device;
      try { await FlutterBluePlus.stopScan(); } catch (_) {}
      await m.useSource(BleHeartRateSource(d), d.platformName.isEmpty ? 'Capteur BLE' : d.platformName);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<MonitorController>();
    return GScaffold(
      title: 'Connexion du capteur',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Center(child: CircleAvatar(radius: 38, backgroundColor: Color(0x1A3D5AFE), child: Icon(Icons.bluetooth_searching_rounded, size: 40, color: C.blue))),
        const SizedBox(height: 10),
        const Center(child: Text('Connexion Bluetooth (BLE)', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900))),
        const Center(child: Text('Recherchez et connectez votre capteur cardiaque.', style: TextStyle(color: C.muted, fontSize: 13))),
        const SizedBox(height: 12),
        if (!_sim) ...[
          AppCard(color: C.blue.withOpacity(.06), child: const Text(
              "Pour détecter votre capteur, l'application a besoin de l'autorisation Bluetooth (et de la localisation sur Android 11 ou moins). Aucune donnée de localisation n'est enregistrée.",
              style: TextStyle(fontSize: 12.5))),
          SectionLabel('Appareils à proximité', trailing: IconButton(onPressed: _scanning ? null : _scan, icon: _scanning
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh_rounded, color: C.blue))),
          SwitchListTile(
              contentPadding: EdgeInsets.zero, dense: true, value: _allDevices,
              onChanged: _scanning ? null : (v) { setState(() => _allDevices = v); _scan(); },
              title: const Text('Afficher tous les appareils', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              subtitle: const Text('Nécessaire pour les montres qui n\'annoncent pas le service cardiaque', style: TextStyle(fontSize: 11.5))),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: C.crit))),
          if (!_asked) OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.search_rounded), label: const Text('Autoriser et rechercher')),
          if (_asked && _results.isEmpty && !_scanning && _error == null)
            const Padding(padding: EdgeInsets.all(12), child: Text('Aucun capteur trouvé. Vérifiez qu\'il est allumé, ou utilisez le mode simulation.', style: TextStyle(color: C.muted))),
          for (final r in _results)
            AppCard(
              margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
              border: _selected?.device.remoteId == r.device.remoteId ? C.blue : null,
              onTap: () => setState(() => _selected = r),
              child: Row(children: [
                const Icon(Icons.favorite_rounded, color: C.red), const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.device.platformName.isEmpty ? 'Appareil inconnu' : r.device.platformName, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('${r.advertisementData.serviceUuids.contains(Guid('180D')) ? 'BPM (0x180D)' : 'Appareil BLE'} • ${r.rssi} dBm', style: const TextStyle(fontSize: 12, color: C.muted)),
                ])),
                if (_selected?.device.remoteId == r.device.remoteId) const Icon(Icons.check_circle_rounded, color: C.blue),
              ]),
            ),
        ],
        const SizedBox(height: 8),
        AppCard(child: Column(children: [
          SwitchListTile(
              contentPadding: EdgeInsets.zero, value: _sim, onChanged: (v) => setState(() => _sim = v),
              secondary: const CircleAvatar(backgroundColor: Color(0x1A6D3FE0), child: Icon(Icons.science_outlined, color: C.purple)),
              title: const Text('Mode simulation', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Tester l\'application sans capteur (données fictives)', style: TextStyle(fontSize: 12))),
          if (_sim) Wrap(spacing: 8, children: [
            for (final s in Scenario.values) ChoiceChip(label: Text(scenarioLabel(s)), selected: _scenario == s, onSelected: (_) => setState(() => _scenario = s)),
          ]),
        ])),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: C.blue),
          onPressed: (_sim || _selected != null) ? _connect : null,
          icon: const Icon(Icons.sync_rounded), label: Text(_sim ? 'Démarrer la simulation' : 'Se connecter')),
        if (m.running) ...[
          const SizedBox(height: 10),
          OutlinedButton(onPressed: () async { await m.stop(); if (context.mounted) Navigator.pop(context); }, child: const Text('Déconnecter la source actuelle')),
        ],
      ]),
    );
  }
}
