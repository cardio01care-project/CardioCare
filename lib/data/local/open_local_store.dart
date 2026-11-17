import 'package:flutter/foundation.dart' show kIsWeb;

import 'local_store.dart';
import 'memory_local_store.dart';
import 'sqlite_database.dart';

/// Choisit la base locale selon la plateforme :
/// - Android / iOS : SQLite (données durables) ;
/// - web, ou si SQLite ne peut pas s'ouvrir : version en mémoire, pour que
///   l'application continue de fonctionner (les données ne survivent alors
///   pas à la fermeture).
Future<LocalStore> openLocalStore() async {
  if (kIsWeb) return MemoryLocalStore();
  try {
    return await SqliteLocalStore.open();
  } catch (_) {
    return MemoryLocalStore();
  }
}
