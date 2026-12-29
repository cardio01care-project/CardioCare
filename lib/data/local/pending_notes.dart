import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Notes du médecin pas encore envoyées. Gardées dans le stockage sécurisé,
/// à part du cache médical : une invalidation du cache ne les efface pas.
class PendingNotes {
  PendingNotes(String userId) : _key = 'cardio_pending_notes_$userId';

  final String _key;
  static const _vault = FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false));
  static Future<void> _tail = Future.value();

  Future<Map<String, Map<String, dynamic>>> all() async {
    final raw = await _vault.read(key: _key);
    if (raw == null) return {};
    return {
      for (final e in (jsonDecode(raw) as Map).entries)
        e.key as String: Map<String, dynamic>.from(e.value as Map)
    };
  }

  Future<void> _change(void Function(Map<String, Map<String, dynamic>>) edit) {
    final job = _tail.then((_) async {
      final notes = await all();
      edit(notes);
      await _vault.write(key: _key, value: jsonEncode(notes));
    });
    _tail = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  Future<void> put(String alertId, Map<String, dynamic> value) =>
      _change((n) => n[alertId] = value);

  /// Ne retire que la version envoyée, pas une note réécrite entre-temps.
  Future<void> remove(String alertId, {int? savedAt}) => _change((n) {
        if (savedAt == null || n[alertId]?['savedAt'] == savedAt) {
          n.remove(alertId);
        }
      });
}
