import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/local/pending_notes.dart';
import '../data/models.dart';
import '../data/supabase_api.dart';

/// One feed per authorized doctor session, shared across visible alert views.
class DoctorAlertsController extends ChangeNotifier
    with WidgetsBindingObserver {
  DoctorAlertsController(this.api) {
    WidgetsBinding.instance.addObserver(this);
  }

  static const refreshInterval = Duration(seconds: 20);
  static const reconnectDelay = Duration(seconds: 2);
  final SupabaseApi api;
  DoctorAlertSnapshot? data;
  bool failed = false;
  int _views = 0;
  bool _disposed = false, _loading = false, _pending = false;
  Timer? _poll, _retry;
  StreamSubscription<void>? _changes;
  RealtimeChannel? _channel;
  Set<String> _subscribed = {};

  Map<String, Map<String, dynamic>> pendingNotes = {};
  bool _sending = false;
  PendingNotes get _store => PendingNotes(api.access.user);

  Future<void> _reloadNotes() async {
    final notes = await _store.all();
    if (_disposed) return;
    pendingNotes = notes;
    notifyListeners();
  }

  /// [base] est l'alerte que le médecin avait sous les yeux.
  Future<void> queueNote(AlertItem base, String? note) async {
    await _store.put(base.id, {
      'note': note,
      'baseNote': base.note,
      'savedAt': DateTime.now().microsecondsSinceEpoch,
      'conflict': false,
    });
    await _reloadNotes();
    unawaited(refresh());
  }

  Future<void> discardNote(String alertId) async {
    await _store.remove(alertId);
    await _reloadNotes();
  }

  /// Le médecin a vu la note du serveur et choisit d'envoyer la sienne.
  Future<void> overwriteNote(AlertItem current) =>
      queueNote(current, pendingNotes[current.id]?['note'] as String?);

  Future<void> _sendNotes(List<AlertItem> alerts) async {
    if (_sending) return;
    _sending = true;
    var sent = false;
    try {
      final notes = await _store.all();
      for (final alert in alerts) {
        final pending = notes[alert.id];
        if (pending == null || pending['conflict'] == true) continue;
        if (_disposed || !api.canWatchDoctorAlerts) break;
        final savedAt = pending['savedAt'] as int;
        final note = pending['note'] as String?;
        if (alert.note == note) {
          await _store.remove(alert.id, savedAt: savedAt);
        } else if (alert.note != pending['baseNote']) {
          // La note a changé sur le serveur : ne rien écraser.
          await _store.put(alert.id, {...pending, 'conflict': true});
        } else {
          try {
            await api.editDoctorAlert(alert, setNote: true, note: note);
            await _store.remove(alert.id, savedAt: savedAt);
            sent = true;
          } catch (_) {
            // Reste en attente ; nouvel essai au prochain rafraîchissement.
          }
        }
      }
      await _reloadNotes();
    } catch (_) {
      // Stockage indisponible : les notes restent en place.
    } finally {
      _sending = false;
      if (sent) unawaited(refresh());
    }
  }

  void attach() {
    _views++;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _start();
    }
  }

  void detach() {
    _views--;
    // Adjacent tabs can swap their listeners in the same frame.
    scheduleMicrotask(() {
      if (!_disposed && _views == 0) _stop();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _views > 0) {
      _start();
    } else {
      _stop();
    }
  }

  void _start() {
    if (_disposed || _poll != null) return;
    _changes = api.changes.listen((_) => refresh());
    _poll = Timer.periodic(refreshInterval, (_) => refresh());
    refresh();
  }

  Future<void> refresh() async {
    final active = _poll;
    if (active == null) return;
    if (_loading) {
      _pending = true;
      return;
    }
    _loading = true;
    try {
      // Postgres events only invalidate the snapshot. RLS and the verified
      // roster are checked again even for a status-only event.
      final snapshot = await api.doctorAlerts();
      if (active != _poll) return;
      data = snapshot;
      failed = false;
      _watch(snapshot.patientIds);
      unawaited(api.canWatchDoctorAlerts
          ? _sendNotes(snapshot.alerts)
          : _reloadNotes().catchError((Object _) {}));
    } catch (_) {
      if (active != _poll) return;
      data = null;
      failed = true;
      if (!api.canWatchDoctorAlerts) _removeChannel();
    } finally {
      _loading = false;
      if (active == _poll) notifyListeners();
      if (_pending) {
        _pending = false;
        unawaited(refresh());
      }
    }
  }

  void _watch(Set<String> ids) {
    if (_poll == null || !api.canWatchDoctorAlerts || ids.isEmpty) {
      _removeChannel();
      return;
    }
    if (_retry != null || (_channel != null && setEquals(ids, _subscribed))) {
      return;
    }
    _removeChannel();
    try {
      final channel = api.client.channel('doctor-alerts-${const Uuid().v4()}');
      _channel = channel;
      _subscribed = ids;
      for (final group in alertPatientGroups(ids)) {
        final filter = PostgresChangeFilter(
            type: PostgresChangeFilterType.inFilter,
            column: 'patient_id',
            value: group);
        for (final event in [
          PostgresChangeEvent.insert,
          PostgresChangeEvent.update
        ]) {
          channel.onPostgresChanges(
            event: event,
            schema: 'public',
            table: 'alerts',
            filter: filter,
            callback: (_) {
              if (identical(channel, _channel)) refresh();
            },
          );
        }
      }
      channel.subscribe((status, error) {
        if (!identical(channel, _channel)) return;
        if (status != RealtimeSubscribeStatus.subscribed) _reconnect();
        // Also closes the gap between loading the roster and joining.
        refresh();
      });
    } catch (_) {
      _reconnect();
    }
  }

  void _reconnect() {
    _removeChannel();
    _retry = Timer(reconnectDelay, () {
      _retry = null;
      if (data == null) {
        refresh();
      } else {
        _watch(data!.patientIds);
      }
    });
  }

  void _removeChannel() {
    final old = _channel;
    _channel = null;
    if (old != null) unawaited(_unsubscribe(old));
  }

  Future<void> _unsubscribe(RealtimeChannel channel) async {
    try {
      await api.client.removeChannel(channel);
    } catch (_) {
      // A disconnected transport can already have removed the channel.
    }
  }

  void _stop() {
    _poll?.cancel();
    _poll = null;
    _retry?.cancel();
    _retry = null;
    _pending = false;
    _changes?.cancel();
    _changes = null;
    _removeChannel();
    data = null;
    failed = false;
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }
}
