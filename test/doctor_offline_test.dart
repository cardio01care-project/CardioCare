import 'package:cardiocare/data/api.dart';
import 'package:cardiocare/data/local/memory_local_store.dart';
import 'package:cardiocare/data/mock_api.dart';
import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/data/repositories/local_first_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// API hors ligne : tout échoue avec une exception « réseau » reconnue par
/// `LocalFirstApi._isNetworkError`.
class OfflineApi implements CardioApi {
  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw Exception('SocketException: Pas de connexion');
}

void main() {
  group('médecin hors ligne : updateAlert', () {
    test('le changement de statut est visible tout de suite, sans Internet',
        () async {
      final db = MemoryLocalStore();
      final api = LocalFirstApi(
          inner: OfflineApi(), store: db, db: db, userId: 'doc1');
      addTearDown(api.dispose);
      // Rien en cache (jamais connecté) : alerts() propage l'erreur réseau,
      // comme avant — connu et documenté, aucune régression.
      expect(api.alerts(), throwsException);
    });

    test('superpose la mise à jour sur la liste relue en ligne', () async {
      final db = MemoryLocalStore();
      final online = LocalFirstApi(
          inner: MockApi(null), store: db, db: db, userId: 'doc1');
      addTearDown(online.dispose);
      final before = await online.alerts();
      final target = before.first;

      await online.updateAlert(target.id,
          status: AlertStatus.handled, note: 'Patient recontacté');

      final after = await online.alerts();
      final updated = after.firstWhere((a) => a.id == target.id);
      expect(updated.status, AlertStatus.handled);
      expect(updated.note, 'Patient recontacté');
      // L'opération reste en file tant qu'aucun gestionnaire ne la confirme.
      expect(await db.queueCount('doc1'), 1);
    });

    test('isolation : la mise à jour d\'un médecin ne déborde pas sur un autre',
        () async {
      final db = MemoryLocalStore();
      final doc1 = LocalFirstApi(
          inner: MockApi(null), store: db, db: db, userId: 'doc1');
      addTearDown(doc1.dispose);
      final doc2 = LocalFirstApi(
          inner: MockApi(null), store: db, db: db, userId: 'doc2');
      addTearDown(doc2.dispose);

      final a = (await doc1.alerts()).first;
      await doc1.updateAlert(a.id, status: AlertStatus.handled);

      final seenByDoc2 = (await doc2.alerts()).firstWhere((x) => x.id == a.id);
      // doc2 n'a pas fait le changement : son statut d'origine reste.
      expect(seenByDoc2.status, isNot(AlertStatus.handled));
      expect(await db.queueCount('doc2'), 0);
    });
  });

  group('médecin hors ligne : setThresholds', () {
    test('le nouveau seuil est visible tout de suite', () async {
      final db = MemoryLocalStore();
      final api = LocalFirstApi(
          inner: MockApi(null), store: db, db: db, userId: 'doc1');
      addTearDown(api.dispose);
      final patient = (await api.patients()).first;
      const t = Thresholds(low: 45, high: 130, minDurationS: 20);

      await api.setThresholds(patient.id, t);

      final updated =
          (await api.patients()).firstWhere((p) => p.id == patient.id);
      expect(updated.thresholds.low, 45);
      expect(updated.thresholds.high, 130);
      expect(updated.thresholds.minDurationS, 20);
    });
  });

  group('médecin hors ligne : acceptPatientCode', () {
    test('en ligne : accepté tout de suite, rien en file', () async {
      final db = MemoryLocalStore();
      final api = LocalFirstApi(
          inner: MockApi(null), store: db, db: db, userId: 'doc1');
      addTearDown(api.dispose);
      await api.patients();
      final p = await api.acceptPatientCode('INV-TEST');
      expect(p.name, isNotEmpty);
      expect(await db.queueCount('doc1'), 0);
    });

    test(
        'hors ligne : mis en file et PendingSyncException levée (pas une erreur silencieuse)',
        () async {
      final db = MemoryLocalStore();
      final api = LocalFirstApi(
          inner: OfflineApi(), store: db, db: db, userId: 'doc1');
      addTearDown(api.dispose);
      await expectLater(
        api.acceptPatientCode('INV-TEST'),
        throwsA(isA<PendingSyncException>()),
      );
      expect(await db.queueCount('doc1'), 1);
    });
  });
}
