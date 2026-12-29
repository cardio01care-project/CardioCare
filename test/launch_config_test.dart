import 'dart:convert';
import 'dart:io';

import 'package:cardiocare/core/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('plain flutter run defaults to the production Android flavor', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
        pubspec,
        matches(RegExp(
          r'^flutter:\s*\n(?:[ \t]+.*\n)*?  default-flavor: production\s*$',
          multiLine: true,
        )));
  });

  test('Android debug loads the shared settings without command-line flags',
      () async {
    final config = await AppConfig.initialize(
      androidDebug: true,
      loadAsset: (path) async {
        expect(path, 'config/env.test.json');
        return jsonEncode({
          'SUPABASE_URL': 'https://fixture.supabase.co',
          'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_fixture',
          'PATIENT_ASSOCIATION_ENABLED': true,
          'CARDIOCARE_ENABLE_SECRETARY_EMAIL_V2': false,
        });
      },
    );
    config.validate(warn: fail);
    expect(AppConfig.current, same(config));
    expect(config.url, 'https://fixture.supabase.co');
    expect(config.patientEnabled, isTrue);
    expect(config.secretaryEnabled, isFalse);
    final release = await AppConfig.initialize(
      androidDebug: false,
      loadAsset: (_) => fail('Release must never read the debug configuration'),
    );
    expect(release.url, isEmpty);
    expect(release.publishableKey, isEmpty);
  });

  test('a missing Android debug asset reports the expected file', () async {
    await expectLater(
      AppConfig.initialize(
          androidDebug: true,
          loadAsset: (_) async => throw const FormatException()),
      throwsA(isA<StateError>()
          .having((e) => e.message, 'file', contains('config/env.test.json'))),
    );
  });

  test(
      'every VS Code profile and run_test.ps1 use the same file and no inline defines',
      () {
    final launch = jsonDecode(File('.vscode/launch.json').readAsStringSync());
    final tasks = jsonDecode(File('.vscode/tasks.json').readAsStringSync());
    final script = File('run_test.ps1').readAsStringSync();
    final run = RegExp(r'^\s*&\s+flutter\s+run\s+(.+)$', multiLine: true)
        .allMatches(script)
        .single
        .group(1)!;
    final arguments = run.trim().split(RegExp(r'\s+'));
    final file = arguments
        .where((arg) => arg.startsWith('--dart-define-from-file='))
        .single;
    expect(file, '--dart-define-from-file=config/env.test.json');
    final inline = RegExp(r'--dart-define(?!-from-file=)|(?:^|\s)-D[A-Z_]');
    expect(script, isNot(matches(inline)));
    final profiles =
        (launch['configurations'] as List).where((p) => p['type'] == 'dart');
    expect(profiles, isNotEmpty);
    for (final profile in profiles) {
      final args = [...profile['toolArgs'], ...?profile['args']];
      expect(
          args.where((a) => a.startsWith('--dart-define-from-file')), [file]);
      expect(args.join(' '), isNot(matches(inline)));
      expect(args, containsAllInOrder(['--flavor', 'production']));
      expect(profile['flutterMode'], 'debug');
      final task = (tasks['tasks'] as List)
          .singleWhere((t) => t['label'] == profile['preLaunchTask']);
      expect(task['command'], 'dart');
      expect(
          task['args'], ['tool/check_test_config.dart', file.split('=').last]);
      expect(script, contains("& dart ${task['args'].join(' ')}"));
    }
  });

  test(
      'the shareable template explicitly enables both activations without offline trust',
      () {
    final template =
        jsonDecode(File('config/env.test.example.json').readAsStringSync());
    final config = AppConfig.fromJson(template);
    config.validate(warn: fail);
    expect(config.patientEnabled, isTrue);
    expect(config.secretaryEnabled, isTrue);
    expect(config.offlineConfigured, isFalse);
  });
}
