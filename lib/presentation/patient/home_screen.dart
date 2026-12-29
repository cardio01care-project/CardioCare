import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/heart_rate_source.dart';
import '../../data/models.dart';
import '../../domain/monitor_controller.dart';
import '../../state/app_state.dart';
import 'alert_screen.dart';
import 'device_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  StreamSubscription<AlertEvent>? _sub;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sub = context.read<MonitorController>().events.listen(_onEvent);
    });
  }

  void _onEvent(AlertEvent e) {
    // Keep the last measurement and automatic recovery visible on this screen.
    if (e.draft.type == 'signal_lost') return;
    if (_open || !mounted) return;
    _open = true;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => AlertScreen(event: e)))
        .then((_) => _open = false);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _confirmSos(MonitorController m) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Envoyer un SOS ?'),
              content: const Text(
                  'Le SOS sera enregistré localement. La réception par un médecin n’est pas garantie. En cas d\'urgence vitale, appelez aussi les secours.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Annuler')),
                FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(110, 44)),
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Envoyer')),
              ],
            ));
    if (ok == true) m.sos();
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<MonitorController>();
    final app = context.watch<AppState>();
    final lost = m.signalLost;
    final st = lost
        ? const SevStyle(C.warn, Icons.sensors_off_rounded, 'Signal perdu')
        : sevStyle(m.state);
    final first = app.user?.name.split(' ').first ?? '';
    final msg = lost
        ? 'Aucune mesure récente. Vérifiez votre capteur.'
        : switch (m.state) {
            Severity.normal => 'Votre fréquence cardiaque est dans la plage normale.',
            Severity.attention =>
              'Valeur hors plage depuis peu. Restez au repos et surveillez.',
            Severity.critical =>
              'Anomalie persistante : réception médicale non confirmée. En cas de symptôme grave, appelez les secours.',
          };
    final connLabel = switch (m.status) {
      SourceStatus.idle => 'Aucun capteur connecté',
      SourceStatus.connecting => 'Connexion en cours…',
      SourceStatus.connected => 'Capteur connecté',
      SourceStatus.reconnecting => 'Connexion perdue : reconnexion…',
    };
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Bonjour $first 👋',
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w900)),
                  Text(lost ? 'Suivi interrompu' : 'Suivi en temps réel',
                      style: const TextStyle(color: C.muted)),
                ])),
            const Brand(size: 34, showTagline: false),
          ]),
          if (m.measurementStorageError || m.droppedMeasurementCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Stockage local : ${m.unsavedMeasurementCount} lot(s) non confirmé(s), '
                '${m.droppedMeasurementCount} lot(s) non conservé(s). '
                'Les données non enregistrées peuvent être perdues si vous fermez l’application.',
                style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
            ),
          const SizedBox(height: 14),
          // Carte principale : jauge + courbe
          AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color.lerp(C.heroA, st.color, .25)!, C.heroB]),
                boxShadow: [
                  BoxShadow(
                      color: st.color.withOpacity(.25),
                      blurRadius: 24,
                      offset: const Offset(0, 10))
                ]),
            child: Column(children: [
              Row(children: [
                Opacity(
                  opacity: lost ? 0.6 : 1,
                  child: BpmGauge(
                    key: ValueKey(lost),
                    bpm: m.bpm,
                    color: lost || m.bpm == null
                        ? Colors.white54
                        : (m.state == Severity.normal
                            ? const Color(0xFF4DFFB0)
                            : st.color)),
                ),
                const SizedBox(width: 16),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Pill(m.bpm == null ? 'En attente' : st.label,
                            color: st.color, icon: st.icon, filled: true),
                      ),
                      const SizedBox(height: 10),
                      if (lost)
                        Text('Dernière mesure : ${fmtTime(m.lastMeasurementAt!.toLocal())}',
                            style: const TextStyle(
                                color: Colors.white, fontWeight: FontWeight.w700))
                      else
                        const Text('Fréquence cardiaque',
                            style: TextStyle(color: Colors.white70, fontSize: 12)),
                      if (!lost && m.smoothed != null)
                        Text('Moyenne lissée : ${m.smoothed!.round()} BPM',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700)),
                      Text(
                          'Seuils personnalisés • Non disponible',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                    ])),
              ]),
              const SizedBox(height: 8),
              BpmChart(
                  dark: true,
                  height: 90,
                  color: lost ? Colors.white38 : null,
                  spots: [
                    for (var i = 0; i < m.series.length; i++)
                      FlSpot(i.toDouble(), m.series[i].toDouble())
                  ]),
            ]),
          ),
          const SizedBox(height: 14),
          // Capteur
          AppCard(
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const DeviceScreen())),
            child: Column(children: [
              Row(children: [
                CircleAvatar(
                    backgroundColor: C.blue.withOpacity(.12),
                    child: const Icon(Icons.bluetooth_rounded, color: C.blue)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(
                          m.running
                              ? (m.sourceName.isEmpty
                                  ? 'Capteur'
                                  : m.sourceName)
                              : 'Capteur',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(connLabel,
                          style: const TextStyle(color: C.muted, fontSize: 12)),
                    ])),
                if (m.battery != null)
                  Pill('${m.battery}%',
                      color: C.ok, icon: Icons.battery_std_rounded),
                const Icon(Icons.chevron_right_rounded, color: C.muted),
              ]),
            ]),
          ),
          const SizedBox(height: 12),
          // État actuel
          AppCard(
            color: st.color.withOpacity(.08),
            border: st.color.withOpacity(.3),
            child: Row(children: [
              Icon(st.icon, color: st.color, size: 30),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(m.bpm == null ? 'État non disponible' : 'État actuel : ${st.label}',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, color: st.color)),
                    Text(m.bpm == null ? 'En attente de mesure' : msg, style: const TextStyle(fontSize: 12.5)),
                  ])),
            ]),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: C.crit,
                minimumSize: const Size.fromHeight(60)),
            onPressed: () => _confirmSos(m),
            child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.phone_in_talk_rounded),
                  SizedBox(width: 10),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('SOS',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w900)),
                    Text("Demander de l'aide",
                        style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w500)),
                  ]),
                ]),
          ),
          const SizedBox(height: 14),
          const DisclaimerNote(compact: true),
        ]);
  }
}
