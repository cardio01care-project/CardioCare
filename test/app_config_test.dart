import 'package:cardiocare/core/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const backend = {
    'SUPABASE_URL': 'https://unit-test.example.invalid',
    'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_test_fixture',
  };
  const patient = 'PATIENT_ASSOCIATION_ENABLED';
  const secretary = 'CARDIOCARE_ENABLE_SECRETARY_EMAIL_V2';

  test('missing activation flags default to enabled and warn by name', () {
    final config = AppConfig.fromJson(backend);
    final warnings = <String>[];
    config.validate(warn: warnings.add);
    expect(config.patientEnabled, isTrue);
    expect(config.secretaryEnabled, isTrue);
    expect(config.offlineConfigured, isFalse);
    expect(warnings, [contains(patient), contains(secretary)]);
  });

  test('JSON booleans and Dart define strings respect explicit true and false',
      () {
    for (final enabled in [true, false]) {
      final config = AppConfig.fromJson({
        ...backend,
        patient: enabled,
        secretary: (!enabled).toString(),
      });
      config.validate(warn: fail);
      expect(config.patientEnabled, enabled);
      expect(config.secretaryEnabled, !enabled);
    }
  });

  test('missing required backend values fail startup', () {
    for (final name in backend.keys) {
      final config = AppConfig.fromJson({...backend}..remove(name));
      expect(
          () => config.validate(warn: fail),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', contains(name))));
    }
  });

  test('invalid or unknown flags cannot silently change behavior', () {
    final invalid = AppConfig.fromJson({...backend, patient: 'yes'});
    expect(() => invalid.validate(warn: fail), throwsStateError);
    expect(() => AppConfig.fromJson({...backend, secretary: null}),
        throwsStateError);
    expect(() => AppConfig.fromJson({...backend, 'UNEXPECTED_FLAG': true}),
        throwsStateError);
  });

  test('offline configuration requires both trust settings', () {
    for (final name in ['OFFLINE_PUBLIC_KEY_B64', 'OFFLINE_ISSUER']) {
      final config = AppConfig.fromJson({...backend, name: 'fixture'});
      expect(() => config.validate(warn: fail), throwsStateError);
    }
  });

  test('debug output reports effective modes without raw settings', () {
    final config = AppConfig.fromJson({
      ...backend,
      patient: true,
      secretary: false,
      'OFFLINE_PUBLIC_KEY_B64': 'test-public-key',
      'OFFLINE_ISSUER': 'test-issuer',
    });
    config.validate(warn: fail);
    final summary = config.debugSummary;
    expect(summary, contains('$patient=true'));
    expect(summary, contains('$secretary=false'));
    expect(summary, contains('offlineConfigured=true'));
    for (final value in [
      ...backend.values,
      config.offlinePublicKey,
      config.offlineIssuer
    ]) {
      expect(summary, isNot(contains(value)));
    }
  });
}
