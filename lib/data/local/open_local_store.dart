import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;

import 'floor/floor_local_store.dart';
import 'local_db.dart';
import 'memory_local_store.dart';

/// Choisit la base locale selon la plateforme :
/// - Android / iOS : SQLite via Floor (données durables) ;
/// - web, ou si SQLite ne peut pas s'ouvrir : version en mémoire, pour que
///   l'application continue de fonctionner (les données ne survivent alors
///   pas à la fermeture).
Future<LocalDb> openLocalStore() async {
  if (kIsWeb) return MemoryLocalStore();
  try {
    final store = await FloorLocalStore.open();
    debugPrint('✅ Base locale : Floor/SQLite ouverte (cardiocare_local.db)');
    return store;
  } catch (e, st) {
    // Repli en mémoire : on garde la trace de l'erreur pour la corriger.
    debugPrint('Base locale Floor indisponible, repli en mémoire : $e\n$st');
    return MemoryLocalStore();
  }
}
