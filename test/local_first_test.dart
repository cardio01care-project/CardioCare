import 'package:cardiocare/data/local/local_store.dart';
import 'package:cardiocare/data/local/memory_local_store.dart';
import 'package:cardiocare/data/mock_api.dart';
import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/data/repositories/local_first_api.dart';
import 'package:cardiocare/domain/analysis_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const me = 'uid-patient-1';
  late MemoryLocalStore store;
  late LocalFirstApi api;
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 11, 14, 12);
    store = MemoryLocalStore();
    api = LocalFirstApi(
      inner: MockApi(null),
      store: store,
      ownPatientId: me,
      ownPatientName: 'Ali Saadi',
      clock: () => now,
    );
  });

  tearDown(() => api.dispose());

  test('mesures : stockées en local avec le statut pending', () async {
    await api.pushMeasurement(72, false);
    now = now.add(const Duration(seconds: 5));
    await api.pushMeasurement(75, true);

    expect(await store.count(LocalTable.measurements), 2);
    expect(await store.count(LocalTable.measurements, status: SyncStatus.pending), 2);

    final r = await api.readings(me, DateTime(2026, 11, 14, 11), DateTime(2026, 11, 14, 13));
    expect(r.map((e) => e.bpm).toList(), [72, 75]);
  });

  test("l'historique d'un patient ne montre pas les données d'un autre", () async {
    await api.pushMeasurement(72, false);
    final other = LocalFirstApi(
      inner: MockApi(null),
      store: store,
      ownPatientId: 'uid-patient-2',
      clock: () => now,
    );
    addTearDown(other.dispose);
    final r = await other.readings('uid-patient-2', DateTime(2026, 11, 14, 11), DateTime(2026, 11, 14, 13));
    expect(r, isEmpty);
  });

  test('les mesures des autres patients viennent de l’API d’origine (médecin)', () async {
    final r = await api.readings('P-1031', DateTime.now().subtract(const Duration(hours: 6)), DateTime.now());
    expect(r, isNotEmpty);
  });

  test('alerte : enregistrée en local, visible dans la liste, et signalée par changes', () async {
    final fired = api.changes.first;
    await api.sendAlert(
      const AlertDraft(
          type: 'tachycardia',
          severityName: 'critical',
          rule: 'bpm_lissé > 120 pendant >= 30s',
          bpm: 135,
          durationS: 45,
          low: 50,
          high: 120),
      simulated: true,
    );
    await fired.timeout(const Duration(seconds: 1));

    expect(await store.count(LocalTable.alerts, status: SyncStatus.pending), 1);
    final list = await api.alerts(patientId: me);
    expect(list, hasLength(1));
    expect(list.first.type, 'tachycardia');
    expect(list.first.severity, Severity.critical);
    expect(list.first.bpm, 135);
    expect(list.first.simulated, isTrue);
    expect(list.first.patientName, 'Ali Saadi');

    expect(await api.alerts(patientId: me, severity: Severity.attention), isEmpty);
  });

  test('symptômes : aller-retour, du plus récent au plus ancien', () async {
    await api.addSymptoms(['Palpitations'], 'après un effort');
    now = now.add(const Duration(minutes: 1));
    await api.addSymptoms(['Vertiges', 'Fatigue inhabituelle'], '');

    final list = await api.symptoms();
    expect(list, hasLength(2));
    expect(list.first.symptoms, ['Vertiges', 'Fatigue inhabituelle']);
    expect(list.last.comment, 'après un effort');
    expect(await store.count(LocalTable.symptoms, status: SyncStatus.pending), 2);
  });

  test('graphique : le nombre de points est limité', () async {
    for (var i = 0; i < 1000; i++) {
      await api.pushMeasurement(60 + i % 10, false);
      now = now.add(const Duration(seconds: 5));
    }
    final r = await api.readings(me, DateTime(2026, 11, 14, 11), DateTime(2026, 11, 15));
    expect(r, isNotEmpty);
    expect(r.length, lessThanOrEqualTo(360));
    expect(await store.count(LocalTable.measurements), 1000);
  });

  test('rétention : jamais de suppression des lignes pending, seulement des synced anciennes', () async {
    now = DateTime(2026, 11, 1);
    await api.pushMeasurement(60, false); // ancienne
    now = DateTime(2026, 11, 14);
    await api.pushMeasurement(61, false); // récente

    await api.purgeOld();
    expect(await store.count(LocalTable.measurements), 2,
        reason: "la ligne ancienne est encore pending : elle ne doit pas être supprimée");

    final pending = await store.unsynced(LocalTable.measurements);
    await store.markSynced(LocalTable.measurements, [pending.first['id'] as String]);
    await api.purgeOld();
    expect(await store.count(LocalTable.measurements), 1);
    expect(await store.count(LocalTable.measurements, status: SyncStatus.pending), 1);
  });

  test("compte médecin : rien n'est écrit dans la base locale", () async {
    final doctor = LocalFirstApi(inner: MockApi(null), store: store, clock: () => now);
    addTearDown(doctor.dispose);
    await doctor.pushMeasurement(80, false);
    expect(await store.count(LocalTable.measurements), 0);
  });
}
