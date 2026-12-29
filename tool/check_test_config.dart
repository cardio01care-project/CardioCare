import 'dart:convert';
import 'dart:io';

import 'package:cardiocare/core/app_config.dart';

void main(List<String> args) {
  try {
    final raw = jsonDecode(File(args.first).readAsStringSync());
    if (raw is! Map<String, dynamic>) throw const FormatException();
    final config = AppConfig.fromJson(raw);
    config.validate(warn: (warning) => stderr.writeln('CardioCare • $warning'));
    if (!RegExp(r'^https://[a-z0-9]+\.supabase\.co$').hasMatch(config.url)) {
      throw StateError(
          'Renseignez SUPABASE_URL avec l’URL de CardioCare-Test.');
    }
    final project = File('supabase/.temp/project-ref');
    if (project.existsSync() &&
        Uri.parse(config.url).host !=
            '${project.readAsStringSync().trim()}.supabase.co') {
      throw StateError(
          'SUPABASE_URL ne correspond pas au projet Supabase lié.');
    }
    if (!RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$')
            .hasMatch(config.publishableKey) ||
        config.publishableKey == 'sb_publishable_EXEMPLE_FICTIF' ||
        config.publishableKey == 'sb_publishable_VOTRE_CLE_PUBLIQUE') {
      throw StateError(
          'Renseignez SUPABASE_PUBLISHABLE_KEY avec la clé publique de CardioCare-Test.');
    }
    if (args.length == 2) {
      final output = File(args.last);
      output.parent.createSync(recursive: true);
      output.writeAsStringSync(jsonEncode(raw));
    }
  } on StateError catch (error) {
    stderr.writeln('CardioCare • ${error.message}');
    exitCode = 1;
  } on FileSystemException {
    stderr.writeln(
        'CardioCare • Copiez config/env.test.example.json vers config/env.test.json et renseignez les valeurs locales.');
    exitCode = 1;
  } on FormatException {
    stderr.writeln('CardioCare • JSON invalide dans config/env.test.json.');
    exitCode = 1;
  }
}
