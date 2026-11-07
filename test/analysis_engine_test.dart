import 'package:cardiocare/domain/analysis_engine.dart';
import 'package:cardiocare/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 1, 1, 10);
  List<AlertDraft> feed(AnalysisEngine e, int bpm, int seconds) {
    final out = <AlertDraft>[];
    for (var i = 0; i <= seconds; i++) {
      final r = e.process(bpm, t0.add(Duration(seconds: i)));
      if (r.alert != null) out.add(r.alert!);
    }
    return out;
  }

  test('valeurs normales : aucune alerte', () {
    final e = AnalysisEngine();
    expect(feed(e, 75, 120), isEmpty);
    expect(e.process(75, t0.add(const Duration(seconds: 121))).state, Severity.normal);
  });

  test('valeurs aberrantes ignorées', () {
    final e = AnalysisEngine();
    expect(e.process(0, t0).valid, isFalse);
    expect(e.process(300, t0).valid, isFalse);
  });

  test('tachycardie persistante : une seule alerte critique (anti-spam)', () {
    final e = AnalysisEngine();
    final a = feed(e, 135, 40);
    expect(a.length, 1);
    expect(a.first.type, 'tachycardia');
    expect(a.first.severity, Severity.critical);
  });

  test('tachycardie brève : attention sans alerte', () {
    final e = AnalysisEngine();
    expect(feed(e, 135, 10), isEmpty);
    expect(e.process(135, t0.add(const Duration(seconds: 11))).state, Severity.attention);
  });

  test('bradycardie persistante', () {
    final e = AnalysisEngine();
    expect(feed(e, 42, 35).single.type, 'bradycardia');
  });

  test('signal perdu', () {
    final e = AnalysisEngine();
    e.process(75, t0);
    expect(e.checkSignal(t0.add(const Duration(seconds: 10))), isNull);
    expect(e.checkSignal(t0.add(const Duration(seconds: 40)))?.type, 'signal_lost');
  });

  test('SOS', () {
    expect(AnalysisEngine().sos(80).severity, Severity.critical);
  });
}
