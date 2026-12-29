import 'package:flutter/foundation.dart' show kIsWeb;

import 'floor/floor_local_store.dart';
import 'local_db.dart';

/// Le mode réel exige une base persistante.
/// StorageGate affiche une erreur et propose de réessayer.
Future<LocalDb> openLocalStore() async {
  if (kIsWeb) {
    throw UnsupportedError('Stockage persistant indisponible sur le web.');
  }
  return FloorLocalStore.open();
}
