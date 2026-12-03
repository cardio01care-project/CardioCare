import 'package:cardiocare/data/api.dart';
import 'package:cardiocare/data/local/memory_local_store.dart';
import 'package:cardiocare/data/mock_api.dart';
import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/data/repositories/local_first_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// API hors ligne : tout échoue.
class OfflineApi implements CardioApi {
  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw Exception('Pas de connexion');
}

void main() {
  test('médecin : la liste de patients est lue depuis le cache hors ligne', () async {
    final db = MemoryLocalStore();
    final online = LocalFirstApi(
        inner: MockApi(null), store: db, db: db, userId: 'doc1');
    addTearDown(online.dispose);
    final list = await online.patients();
    expect(list, isNotEmpty);
    expect(online.patientsFromCache, isFalse);

    final offline = LocalFirstApi(
        inner: OfflineApi(), store: db, db: db, userId: 'doc1');
    addTearDown(offline.dispose);
    final cached = await offline.patients();
    expect(cached.map((p) => p.id), list.map((p) => p.id));
    expect(offline.patientsFromCache, isTrue);
    expect(offline.patientsCachedAt, isNotNull);
    expect(cached.first.thresholds.high, list.first.thresholds.high);
  });

  test("le cache d'un médecin n'est pas lisible par un autre compte", () async {
    final db = MemoryLocalStore();
    final online = LocalFirstApi(
        inner: MockApi(null), store: db, db: db, userId: 'doc1');
    addTearDown(online.dispose);
    await online.patients();

    final other = LocalFirstApi(
        inner: OfflineApi(), store: db, db: db, userId: 'doc2');
    addTearDown(other.dispose);
    expect(other.patients(), throwsException);
  });

  test('sans connexion ni cache : l’erreur est propagée', () async {
    final db = MemoryLocalStore();
    final api = LocalFirstApi(
        inner: OfflineApi(), store: db, db: db, userId: 'doc1');
    addTearDown(api.dispose);
    expect(api.patients(), throwsException);
  });

  test('Role : le rôle secrétaire existe', () {
    expect(Role.values, contains(Role.secretary));
  });
}
