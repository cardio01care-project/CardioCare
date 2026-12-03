import 'dart:convert';

import 'package:cardiocare/data/local/local_db.dart';
import 'package:cardiocare/data/local/local_store.dart';
import 'package:cardiocare/data/local/memory_local_store.dart';
import 'package:cardiocare/data/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Faux serveur : confirme, refuse ou est indisponible selon le scénario.
class FakeRemote implements RemoteSync {
  /// Nombre d'appels, et lignes reçues par id (le serveur est idempotent).
  int calls = 0;
  final Map<String, Map<String, Object?>> server = {};
  Object? error;
  Set<String> dropIds = {};

  @override
  Future<Set<String>> upsert(
      LocalTable table, List<Map<String, Object?>> rows) async {
    calls++;
    if (error != null) throw error!;
    final ok = <String>{};
    for (final r in rows) {
      final id = r['id'] as String;
      if (dropIds.contains(id)) continue;
      server[id] = r;
      ok.add(id);
    }
    return ok;
  }
}

Map<String, Object?> m(String id, String patient, int t,
        {String status = 'pending'}) =>
    {
      'id': id,
      'patient_id': patient,
      'bpm': 70,
      'simulated': 0,
      'measured_at': t,
      'created_at': t,
      'updated_at': t,
      'sync_status': status,
    };

void main() {
  late MemoryLocalStore db;
  late FakeRemote remote;
  late DateTime now;

  SyncService service(String user, {Map<String, OpHandler> handlers = const {}}) =>
      SyncService(
          db: db,
          remote: remote,
          userId: user,
          handlers: handlers,
          clock: () => now);

  setUp(() {
    db = MemoryLocalStore();
    remote = FakeRemote();
    now = DateTime(2026, 12, 3, 12);
  });

  test('succès : la ligne devient synced seulement après confirmation', () async {
    await db.put(LocalTable.measurements, m('a', 'u1', 1));
    final r = await service('u1').syncNow();
    expect(r.sent, 1);
    expect(remote.server.keys, ['a']);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.synced), 1);
  });

  test('échec réseau : failed, jamais supprimée, puis renvoyée sans doublon', () async {
    await db.put(LocalTable.measurements, m('a', 'u1', 1));
    final s = service('u1');
    remote.error = Exception('réseau coupé');
    final r1 = await s.syncNow();
    expect(r1.failed, 1);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.failed), 1);
    expect(await db.count(LocalTable.measurements), 1);

    // Retour d'Internet : on attend la fin du délai puis on renvoie.
    remote.error = null;
    now = now.add(const Duration(minutes: 10));
    final r2 = await s.syncNow();
    expect(r2.sent, 1);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.synced), 1);
    expect(remote.server.length, 1); // une seule ligne côté serveur
  });

  test('idempotent : renvoyer la même ligne ne crée pas de doublon', () async {
    await db.put(LocalTable.measurements, m('a', 'u1', 1));
    await service('u1').syncNow();
    // Simule une confirmation perdue : la ligne repasse pending.
    await db.markStatus(LocalTable.measurements, ['a'], SyncStatus.pending);
    await service('u1').syncNow();
    expect(remote.server.length, 1);
    expect(remote.calls, 2);
  });

  test("ligne non confirmée par le serveur : reste failed, pas synced", () async {
    await db.put(LocalTable.measurements, m('a', 'u1', 1));
    await db.put(LocalTable.measurements, m('b', 'u1', 2));
    remote.dropIds = {'b'};
    final r = await service('u1').syncNow();
    expect(r.sent, 1);
    expect(r.failed, 1);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.synced), 1);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.failed), 1);
  });

  test('serveur sans tables : les lignes restent pending (aucune perte)', () async {
    await db.put(LocalTable.measurements, m('a', 'u1', 1));
    bool? available;
    final s = SyncService(
        db: db,
        remote: remote,
        userId: 'u1',
        clock: () => now,
        onAvailabilityChanged: (v) => available = v);
    remote.error = const SyncUnavailable('table absente');
    await s.syncNow();
    expect(available, false);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.pending), 1);
  });

  test("isolation : on n'envoie jamais les lignes d'un autre compte", () async {
    await db.put(LocalTable.measurements, m('mine', 'u1', 1));
    await db.put(LocalTable.measurements, m('theirs', 'u2', 2));
    await service('u1').syncNow();
    expect(remote.server.keys, ['mine']);
    // Les lignes de u2 attendent sa prochaine connexion, intactes.
    expect(await db.count(LocalTable.measurements, status: SyncStatus.pending), 1);
    expect((await db.unsynced(LocalTable.measurements, patientId: 'u2')).length, 1);
  });

  test("reprise après interruption : syncing repasse à pending", () async {
    await db.put(LocalTable.measurements, m('a', 'u1', 1, status: 'syncing'));
    await db.resetSyncing('u1');
    expect(await db.count(LocalTable.measurements, status: SyncStatus.pending), 1);
  });

  test("purge : jamais de suppression d'une ligne non confirmée", () async {
    await db.put(LocalTable.measurements, m('old-pending', 'u1', 1));
    await db.put(LocalTable.measurements, m('old-synced', 'u1', 2, status: 'synced'));
    final n = await db.purgeSynced(LocalTable.measurements,
        before: DateTime.fromMillisecondsSinceEpoch(1000));
    expect(n, 1);
    expect(await db.count(LocalTable.measurements), 1);
    expect(await db.count(LocalTable.measurements, status: SyncStatus.pending), 1);
  });

  test("attente croissante entre deux échecs", () {
    expect(SyncService.backoff(0), const Duration(seconds: 5));
    expect(SyncService.backoff(1), const Duration(seconds: 10));
    expect(SyncService.backoff(3), const Duration(seconds: 40));
    expect(SyncService.backoff(20), const Duration(seconds: 300));
  });

  test("file d'opérations : sans gestionnaire l'opération reste en file", () async {
    await db.queuePut({
      'id': 'op1',
      'user_id': 'u1',
      'kind': 'sec.request.answer',
      'payload': jsonEncode({'id': 'R1', 'accept': true}),
      'attempts': 0,
      'last_error': null,
      'next_retry_at': 0,
      'created_at': 1,
    });
    await service('u1').syncNow();
    expect(await db.queueCount('u1'), 1);
  });

  test("file d'opérations : confirmée → retirée ; échec → conservée", () async {
    for (final id in ['ok', 'ko']) {
      await db.queuePut({
        'id': id,
        'user_id': 'u1',
        'kind': 'k.$id',
        'payload': '{}',
        'attempts': 0,
        'last_error': null,
        'next_retry_at': 0,
        'created_at': id == 'ok' ? 1 : 2,
      });
    }
    final s = service('u1', handlers: {
      'k.ok': (_) async {},
      'k.ko': (_) async => throw Exception('refusé'),
    });
    final r = await s.syncNow();
    expect(r.failed, 1);
    expect(await db.queueCount('u1'), 1); // 'ko' conservée
    expect((await db.queueDue('u1', nowMs: 0)), isEmpty); // nouvel essai plus tard
  });

  test('cache : isolé par compte, avec sa date', () async {
    await db.cachePut('u1', 'patients', '[1]', 111);
    expect(await db.cacheGet('u1', 'patients'), ('[1]', 111));
    expect(await db.cacheGet('u2', 'patients'), isNull);
  });

  test('lastSync : date de la dernière synchro réussie', () async {
    final s = service('u1');
    expect(await s.lastSync(), isNull);
    await db.put(LocalTable.measurements, m('a', 'u1', 1));
    await s.syncNow();
    expect(await s.lastSync(), now);
  });
}
