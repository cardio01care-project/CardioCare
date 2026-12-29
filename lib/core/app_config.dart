import 'dart:convert';

/// Configuration shared by all launchers. Diagnostics never
/// include credentials, URLs, issuers or raw environment values.
class AppConfig {
  const AppConfig({
    this.url = '',
    this.publishableKey = '',
    this.offlinePublicKey = '',
    this.offlineIssuer = '',
    String? patientAssociation,
    String? secretaryEmail,
  })  : _patient = patientAssociation,
        _secretary = secretaryEmail;

  static const _url = 'SUPABASE_URL';
  static const _key = 'SUPABASE_PUBLISHABLE_KEY';
  static const _patientFlag = 'PATIENT_ASSOCIATION_ENABLED';
  static const _secretaryFlag = 'CARDIOCARE_ENABLE_SECRETARY_EMAIL_V2';
  static const _publicKey = 'OFFLINE_PUBLIC_KEY_B64';
  static const _issuer = 'OFFLINE_ISSUER';

  static const _compiled = AppConfig(
    url: String.fromEnvironment(_url),
    publishableKey: String.fromEnvironment(_key),
    patientAssociation: bool.hasEnvironment(_patientFlag)
        ? String.fromEnvironment(_patientFlag)
        : null,
    secretaryEmail: bool.hasEnvironment(_secretaryFlag)
        ? String.fromEnvironment(_secretaryFlag)
        : null,
    offlinePublicKey: String.fromEnvironment(_publicKey),
    offlineIssuer: String.fromEnvironment(_issuer),
  );

  static AppConfig _current = _compiled;
  static AppConfig get current => _current;

  /// Explicit defines take precedence. Never fill an incomplete backend
  /// configuration from a different project or load test settings in release.
  static Future<AppConfig> initialize({
    required bool androidDebug,
    required Future<String> Function(String) loadAsset,
  }) async {
    const hasDefines = bool.hasEnvironment(_url) ||
        bool.hasEnvironment(_key) ||
        bool.hasEnvironment(_patientFlag) ||
        bool.hasEnvironment(_secretaryFlag) ||
        bool.hasEnvironment(_publicKey) ||
        bool.hasEnvironment(_issuer);
    if (!androidDebug || hasDefines) return _current = _compiled;
    try {
      final raw = jsonDecode(await loadAsset('config/env.test.json'));
      if (raw is! Map<String, dynamic>) throw const FormatException();
      return _current = AppConfig.fromJson(raw);
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError(
          'Configuration Android absente ou invalide. Vérifiez config/env.test.json.');
    }
  }

  /// Preflight checks the JSON before Flutter embeds it in the application.
  factory AppConfig.fromJson(Map<String, dynamic> values) {
    const allowed = {
      _url,
      _key,
      _patientFlag,
      _secretaryFlag,
      _publicKey,
      _issuer
    };
    for (final entry in values.entries) {
      if (!allowed.contains(entry.key)) {
        throw StateError(
            'Paramètre inconnu. Vérifiez le modèle de configuration.');
      }
      final flag = entry.key == _patientFlag || entry.key == _secretaryFlag;
      if (entry.value is! String && !(flag && entry.value is bool)) {
        throw StateError('Type invalide pour ${entry.key}.');
      }
    }
    return AppConfig(
      url: values[_url] ?? '',
      publishableKey: values[_key] ?? '',
      patientAssociation: values[_patientFlag]?.toString(),
      secretaryEmail: values[_secretaryFlag]?.toString(),
      offlinePublicKey: values[_publicKey] ?? '',
      offlineIssuer: values[_issuer] ?? '',
    );
  }

  final String url, publishableKey, offlinePublicKey, offlineIssuer;
  final String? _patient, _secretary;

  static bool _enabled(String name, String? value) => switch (value) {
        null || 'true' => true,
        'false' => false,
        _ => throw StateError('$name doit valoir true ou false.'),
      };

  bool get patientEnabled => _enabled(_patientFlag, _patient);
  bool get secretaryEnabled => _enabled(_secretaryFlag, _secretary);
  bool get offlineConfigured =>
      offlinePublicKey.trim().isNotEmpty && offlineIssuer.trim().isNotEmpty;

  void validate({required void Function(String) warn}) {
    if (url.trim().isEmpty || publishableKey.trim().isEmpty) {
      throw StateError(
          'SUPABASE_URL et SUPABASE_PUBLISHABLE_KEY sont obligatoires.');
    }
    if ((offlinePublicKey.isNotEmpty || offlineIssuer.isNotEmpty) &&
        !offlineConfigured) {
      throw StateError(
          'OFFLINE_PUBLIC_KEY_B64 et OFFLINE_ISSUER doivent être fournis ensemble.');
    }
    for (final entry
        in {_patientFlag: _patient, _secretaryFlag: _secretary}.entries) {
      _enabled(entry.key, entry.value);
      if (entry.value == null) {
        warn('${entry.key} absent. Valeur par défaut utilisée : true.');
      }
    }
  }

  String get debugSummary =>
      'CardioCare • SUPABASE_URL=${url.isNotEmpty ? "définie" : "absente"} '
      'SUPABASE_PUBLISHABLE_KEY=${publishableKey.isNotEmpty ? "définie" : "absente"} '
      '$_patientFlag=$patientEnabled $_secretaryFlag=$secretaryEnabled '
      'offlineConfigured=$offlineConfigured';
}
