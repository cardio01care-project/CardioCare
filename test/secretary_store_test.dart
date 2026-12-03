import 'dart:convert';

import 'package:cardiocare/data/local/local_db.dart';
import 'package:cardiocare/data/local/memory_local_store.dart';
import 'package:cardiocare/data/secretary_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemoryLocalStore db;

  setUp(() => db = MemoryLocalStore());

  SecretaryStore store(String user, {bool seed = false}) =>
      SecretaryStore(db: db, userId: user, seedDemo: seed);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('les patients créés survivent à la fermeture de l’application', () async {
    final a = store('sec1');
    await a.load();
    final p = a.createPatient(
        name: 'Ali Saadi', email: 'ali@mail.fr', age: 42, sex: 'Homme');
    a.generateCode(p);
    await settle();

    final b = store('sec1'); // « nouvelle ouverture »
    await b.load();
    expect(b.patients.length, 1);
    expect(b.patients.first.name, 'Ali Saadi');
    expect(b.patients.first.code, p.code);
    expect(b.patients.first.codeExpiresAt, isNotNull);
  });

  test("le mot de passe n'est jamais stocké (ni ligne ni file)", () async {
    final a = store('sec1');
    await a.load();
    a.createPatient(
        name: 'Ali', email: 'ali@mail.fr', age: 42, sex: 'Homme');
    await settle();
    final rows = await db.secList(SecTable.patients, 'sec1');
    final ops = await db.queueDue('sec1', nowMs: 1 << 50);
    final all = jsonEncode([rows, ops]).toLowerCase();
    expect(all.contains('password'), isFalse);
    expect(all.contains('mot_de_passe'), isFalse);
  });

  test('chaque action ajoute une opération à la file de synchronisation', () async {
    final a = store('sec1', seed: true);
    await a.load();
    a.answer(a.requests.first, true);
    a.setFollowUp(a.alerts.first, FollowUp.sent);
    await settle();
    final kinds = [
      for (final o in await db.queueDue('sec1', nowMs: 1 << 50)) o['kind']
    ];
    expect(kinds, containsAll(['sec.request.answer', 'sec.alert.followup']));
    // Et l'état est durable.
    final b = store('sec1', seed: true);
    await b.load();
    expect(b.requests.first.state, RequestState.accepted);
    expect(b.alerts.first.followUp, FollowUp.sent);
  });

  test('isolation : une autre secrétaire ne voit pas ces données', () async {
    final a = store('sec1');
    await a.load();
    a.createPatient(name: 'Ali', email: 'a@b.fr', age: 40, sex: 'Homme');
    await settle();
    final other = store('sec2');
    await other.load();
    expect(other.patients, isEmpty);
    expect(await db.queueCount('sec2'), 0);
  });

  test('les données d’exemple ne sont semées qu’une seule fois', () async {
    final a = store('sec1', seed: true);
    await a.load();
    expect(a.patients, isNotEmpty);
    a.requests.clear();
    final b = store('sec1', seed: true);
    await b.load();
    expect(b.patients.length, a.patients.length); // pas de doublons
  });

  test('sans seed (production) : base vide', () async {
    final a = store('sec1');
    await a.load();
    expect(a.patients, isEmpty);
    expect(a.requests, isEmpty);
    expect(a.alerts, isEmpty);
  });
}
