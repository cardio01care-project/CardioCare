import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/local/local_db.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';

class SecretaryAlertsScreen extends StatelessWidget {
  const SecretaryAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    final version = state.permissionsVersion;
    final generation = state.authorizedGeneration;
    if (user == null ||
        user.role != Role.secretary ||
        version == null ||
        generation == null) {
      return const Center(
          child: Text('Connexion requise pour consulter les alertes.'));
    }
    return _Alerts((user.id, version, generation));
  }
}

class _Alerts extends StatefulWidget {
  _Alerts(this.session) : super(key: ValueKey(session));
  final (String, int, int) session;

  @override
  State<_Alerts> createState() => _AlertsState();
}

typedef _Alert = ({
  String name,
  String type,
  Severity severity,
  int? bpm,
  int duration,
  DateTime date,
  AlertStatus status
});

enum _Filter {
  pending('Non traitées', 'Aucune alerte en attente de traitement.'),
  handled('Traitées', 'Aucune alerte traitée pour le moment.'),
  all('Toutes', 'Aucune alerte médicale pour le moment.');

  const _Filter(this.label, this.empty);
  final String label, empty;
}

extension on _Alert {
  bool get handled => status == AlertStatus.handled;
  int get priority => handled
      ? 2
      : severity == Severity.critical
          ? 0
          : 1;

  // The RPC omits IDs. Status and list position can change during a refresh.
  (String, DateTime, String, Severity, int?, int) get identity =>
      (name, date, type, severity, bpm, duration);

  String get relativeTime {
    final age = DateTime.now().difference(date);
    if (age.inMinutes < 1) return 'à l’instant';
    if (age.inHours < 1) return 'il y a ${age.inMinutes} min';
    if (age.inDays < 1) return 'il y a ${age.inHours} h';
    return 'il y a ${age.inDays} j';
  }
}

class _AlertsState extends State<_Alerts> with WidgetsBindingObserver {
  static const _interval = Duration(seconds: 10);
  Timer? _timer;
  Future<void>? _pending;
  List<_Alert>? _rows;
  _Filter _filter = _Filter.pending;
  (String, DateTime, String, Severity, int?, int)? _open;
  bool _failed = false;
  DateTime? _offlineSince;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _start();
    }
  }

  void _start() {
    _timer ??= Timer.periodic(_interval, (_) => _refresh());
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
      _timer = null;
      _pending = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() {
    final cycle = _timer;
    if (cycle == null) return Future.value();
    return _pending ??= _load(cycle).whenComplete(() {
      if (identical(_timer, cycle)) _pending = null;
    });
  }

  Future<void> _load(Timer cycle) async {
    final state = context.read<AppState>();
    final client = context.read<SupabaseClient?>();
    bool current() =>
        mounted &&
        identical(_timer, cycle) &&
        state.user?.role == Role.secretary &&
        client?.auth.currentUser?.id == widget.session.$1 &&
        widget.session ==
            (
              state.user?.id,
              state.permissionsVersion,
              state.authorizedGeneration
            );
    try {
      if (client == null || !current()) throw StateError('Session expirée');
      final db = context.read<LocalDb?>();
      if (db == null) throw StateError('Base locale indisponible');
      final reads = state.medicalReads(db);
      final snapshot = await reads.transaction(() => reads.read(
          'secretary:alerts',
          () async => <String, Object?>{
                'at': DateTime.now().millisecondsSinceEpoch,
                'rows': await client
                    .rpc('cardio_secretary_alerts')
                    .timeout(const Duration(seconds: 15)),
              })) as Map;
      final result = snapshot['rows'];
      if (!current()) throw StateError('Session expirée');
      final rows = [
        for (final row in result as List)
          (
            name: row['patient_name'] as String,
            type: alertTypeLabel(row['type'] as String),
            severity: Severity.values.byName(row['severity'] as String),
            bpm: row['bpm'] as int?,
            duration: row['duration_s'] as int,
            date: DateTime.parse(row['occurred_at'] as String).toLocal(),
            status: AlertStatus.values.byName(row['status'] as String),
          ),
      ];
      rows.sort((a, b) {
        final order = a.priority.compareTo(b.priority);
        return order == 0 ? b.date.compareTo(a.date) : order;
      });
      setState(() {
        if (!rows.any((a) => a.identity == _open)) _open = null;
        _rows = rows;
        _offlineSince = state.isOfflineAuthorized
            ? DateTime.fromMillisecondsSinceEpoch(snapshot['at'] as int)
            : null;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || !identical(_timer, cycle)) return;
      setState(() {
        _rows = null;
        _failed = true;
      });
    }
  }

  Widget _summary(int count, String label, IconData icon, Color color) {
    return Expanded(
        child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 8),
          Flexible(
              child: Text('$count',
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]),
    ));
  }

  Widget _header(List<_Alert>? rows) {
    final pending = rows?.where((a) => !a.handled);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Alertes médicales',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 16),
      if (rows != null && _offlineSince != null)
        Text(
            'Hors ligne • Liste du ${fmtLong(_offlineSince!)} à ${fmtTimeS(_offlineSince!)}. De nouvelles alertes peuvent manquer.'),
      if (pending != null) ...[
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _summary(
              pending.length,
              'Non traitées',
              Icons.notifications_active_outlined,
              Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          _summary(pending.where((a) => a.severity == Severity.critical).length,
              'Dont critiques', Icons.report_rounded, C.crit),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 6, children: [
          for (final filter in _Filter.values)
            ChoiceChip(
              label: Text(filter.label),
              showCheckmark: false,
              selected: _filter == filter,
              onSelected: (_) => setState(() => _filter = filter),
            ),
        ]),
        const SizedBox(height: 8),
      ],
    ]);
  }

  Widget _card(_Alert a) {
    final style = sevStyle(a.severity);
    final open = _open == a.identity;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
              border: Border(left: BorderSide(color: style.color, width: 5))),
          child: InkWell(
            onTap: () => setState(() => _open = open ? null : a.identity),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      CircleAvatar(
                          radius: 20,
                          backgroundColor: style.color.withValues(alpha: .12),
                          child: Icon(style.icon,
                              color: style.color, semanticLabel: style.label)),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(a.name,
                                style: const TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w800)),
                            Text(a.type,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                          ])),
                      Icon(open ? Icons.expand_less : Icons.expand_more),
                    ]),
                    const SizedBox(height: 12),
                    Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (a.bpm == null)
                            const Text('BPM non disponible')
                          else
                            Text('${a.bpm} BPM',
                                style: theme.textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800)),
                          StatusPill(a.status),
                        ]),
                    const SizedBox(height: 8),
                    Text(
                        '${a.relativeTime} • ${fmtLong(a.date)} à ${fmtTimeS(a.date)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                    if (open) ...[
                      const SizedBox(height: 14),
                      Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SevPill(a.severity),
                            if (a.duration > 0)
                              Text('Durée : ${fmtDuration(a.duration)}'),
                          ]),
                      const SizedBox(height: 12),
                      const Row(children: [
                        Icon(Icons.visibility_outlined, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                            child: Text(
                                'Lecture seule : le médecin traite l’alerte.')),
                      ]),
                    ],
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final visible = rows
        ?.where((a) => switch (_filter) {
              _Filter.pending => !a.handled,
              _Filter.handled => a.handled,
              _Filter.all => true,
            })
        .toList();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount:
            1 + (visible == null || visible.isEmpty ? 1 : visible.length),
        itemBuilder: (context, index) {
          if (index == 0) return _header(rows);
          if (_failed) {
            return Column(children: [
              const Text(
                  'Impossible de charger les alertes. Vérifiez votre connexion.'),
              TextButton(onPressed: _refresh, child: const Text('Réessayer')),
            ]);
          }
          if (visible == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (visible.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(children: [
                Icon(Icons.notifications_none_rounded,
                    size: 42, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 12),
                Text(_filter.empty, textAlign: TextAlign.center),
              ]),
            );
          }
          return _card(visible[index - 1]);
        },
      ),
    );
  }
}
