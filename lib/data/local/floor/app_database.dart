import 'dart:async';

import 'package:floor_community/floor.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import 'daos.dart';
import 'entities.dart';

// Fichier généré par : dart run build_runner build
part 'app_database.g.dart';

/// Base Floor de CardioCare (SQLite sur le téléphone).
///
/// - version 1 : mesures, alertes, symptômes (créée à l'origine avec sqflite) ;
/// - version 2 : + espace secrétaire, file d'opérations, cache.
///
/// Pour changer la structure plus tard : augmenter `version` et ajouter une
/// `Migration(n, n+1, ...)` — ne jamais supprimer la base.
@Database(
  version: 2,
  entities: [
    MeasurementEntity,
    AlertEntity,
    SymptomEntity,
    SecPatientEntity,
    SecRequestEntity,
    SecAlertEntity,
    SyncOpEntity,
    CacheEntryEntity,
  ],
)
abstract class AppDatabase extends FloorDatabase {
  MeasurementDao get measurementDao;
  AlertDao get alertDao;
  SymptomDao get symptomDao;
  SecretaryDao get secretaryDao;
  SyncOpDao get syncOpDao;
  CacheDao get cacheDao;
}
