import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';

final associatedPatientBackendUrl = AppConfig.current.url;
final associatedPatientPublishableKey = AppConfig.current.publishableKey;
final associatedPatientCloudEnabled = AppConfig.current.patientEnabled &&
    associatedPatientBackendUrl.isNotEmpty &&
    associatedPatientPublishableKey.isNotEmpty;

Uri? associatedPatientBackendUri(String url) {
  final uri = Uri.tryParse(url);
  if (url != url.trim() ||
      uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  return uri;
}

class OnboardingException implements Exception {
  final String message;
  final bool applySendCooldown;

  const OnboardingException(this.message, {this.applySendCooldown = false});

  @override
  String toString() => message;
}

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
  caseSensitive: false,
);

bool _isUuid(Object? value) => value is String && _uuidPattern.hasMatch(value);

bool isValidPatientCin(String value) {
  final normalized = value.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
  return normalized.isNotEmpty &&
      utf8.encode(normalized).length <= 64 &&
      !normalized.codeUnits.any((unit) => unit < 32 || unit == 127);
}

class CreatedPatientAccount {
  final String patientId;
  final String requestId;
  final String deliveryStatus;
  final String? maskedEmail;

  const CreatedPatientAccount({
    required this.patientId,
    required this.requestId,
    required this.deliveryStatus,
    this.maskedEmail,
  });

  factory CreatedPatientAccount.fromResponse(Object? data) {
    if (data is! Map ||
        data['status'] != 'pending_identity' ||
        !_isUuid(data['patient_id']) ||
        !_isUuid(data['request_id']) ||
        !const {'sent', 'provider_failed', 'timeout', 'not_requested'}.contains(data['delivery_status']) ||
        (data['masked_email'] != null &&
            (data['masked_email'] is! String ||
                !RegExp(r'^[^\s@]\*{3}@[^\s@]+$')
                    .hasMatch(data['masked_email'] as String))) ||
        (data['delivery_status'] == 'sent' && data['masked_email'] == null)) {
      throw const OnboardingException(
        'Creation du compte non confirmee.',
      );
    }

    return CreatedPatientAccount(
      patientId: data['patient_id'] as String,
      requestId: data['request_id'] as String,
      deliveryStatus: data['delivery_status'] as String,
      maskedEmail: data['masked_email'] as String?,
    );
  }
}

class VerifiedPatientIdentity {
  final String requestId;
  final String activationToken;

  const VerifiedPatientIdentity({
    required this.requestId,
    required this.activationToken,
  });

  factory VerifiedPatientIdentity.fromResponse(
    Object? data,
  ) {
    if (data is! Map ||
        data['status'] != 'pending_approval' ||
        !_isUuid(data['request_id']) ||
        data['activation_token'] is! String ||
        !RegExp(r'^[0-9a-f]{64}$')
            .hasMatch(data['activation_token'] as String)) {
      throw const OnboardingException(
        'Verification non confirmee.',
      );
    }

    return VerifiedPatientIdentity(
      requestId: data['request_id'] as String,
      activationToken: data['activation_token'] as String,
    );
  }
}

class PatientOnboardingApi {
  final SupabaseClient client;

  PatientOnboardingApi(this.client);

  String _requireUser() {
    final session = client.auth.currentSession;

    if (session == null || client.auth.currentUser?.id != session.user.id) {
      throw const OnboardingException(
        'Connexion authentifiee necessaire.',
      );
    }

    return session.user.id;
  }

  void _checkUser(String expected) {
    if (client.auth.currentUser?.id != expected ||
        client.auth.currentSession?.user.id != expected) {
      throw const OnboardingException(
        'La session a change. Verifiez votre compte.',
      );
    }
  }

  Future<Object?> _invoke(
    String function,
    Map<String, dynamic> body,
    int expectedStatus, {
    bool authenticated = true,
  }) async {
    final session = client.auth.currentSession;

    if (authenticated && session == null) {
      throw const OnboardingException(
        'Connexion authentifiee necessaire.',
      );
    }

    try {
      final response = await client.functions.invoke(
        function,
        body: body,
        headers: authenticated
            ? {
                'Authorization': 'Bearer ${session!.accessToken}',
              }
            : null,
      ).timeout(const Duration(seconds: 90));

      if (response.status != expectedStatus) {
        throw const OnboardingException(
          'Operation non confirmee.',
        );
      }

      return response.data;
    } on FunctionException catch (error) {
      if (function == 'create-patient' && error.status == 409 &&
          error.details is Map && (error.details as Map)['code'] == 'patient_cin_exists') {
        throw const OnboardingException('Un patient avec ce CIN existe déjà.');
      }
      if (function == 'reissue-patient-code' && error.details is Map) {
        final code = (error.details as Map)['code'];
        if (error.status == 429 && code == 'otp_rate_limited') {
          throw const OnboardingException(
            'Supabase Auth limite les envois. Patientez avant de réessayer.',
            applySendCooldown: true,
          );
        }
        if (error.status == 409 && code == 'legacy_identity_reference_missing') {
          throw const OnboardingException(
            'Ce dossier ancien ne contient pas de référence d’identité vérifiable. '
            'Si le patient possède encore un code valide, il peut l’utiliser. '
            'Sinon, contactez le support pour récupérer le dossier.',
          );
        }
        if (code == 'patient_email_missing') {
          throw const OnboardingException('Ce patient n’a pas d’adresse e-mail utilisable.');
        }
        if (error.status == 409 && code == 'request_mismatch') {
          throw const OnboardingException(
            'Le dossier sélectionné a changé. Actualisez la liste des patients.',
          );
        }
        if (error.status == 403 && code == 'reissue_not_eligible') {
          throw const OnboardingException(
            'Aucun code envoyé. Le serveur refuse l’envoi pour ce dossier. '
            'Vérifiez qu’il est en attente d’activation et qu’il appartient à votre espace.',
          );
        }
        if (error.status == 403 && code == 'rotation_refused') {
          throw const OnboardingException(
            'Envoi refusé. Vérifiez le délai de 60 secondes, la limite de trois rééditions ou l’état du dossier.',
          );
        }
        if (error.status == 503 && code == 'rotation_unconfirmed') {
          throw const OnboardingException(
            'Réédition non confirmée. Le code a pu changer. Vérifiez le dossier avant de réessayer.',
          );
        }
        if (error.status == 503 && code == 'reissue_not_started') {
          throw const OnboardingException(
            'Le serveur n’a pas démarré la réédition. Le code existant reste inchangé. Contactez le support.',
          );
        }
      }

      if (error.status == 401 || error.status == 403) {
        throw const OnboardingException(
          'Operation non autorisee.',
        );
      }

      if (error.status == 409) {
        throw const OnboardingException(
          'Un compte utilise deja cette adresse email.',
        );
      }

      if (error.status == 400) {
        throw const OnboardingException(
          'Informations incorrectes ou demande invalide.',
        );
      }

      if (function == 'create-patient' &&
          error.status == 503 &&
          error.details is Map) {
        final code = (error.details as Map)['code'];
        if (code == 'patient_creation_not_started') {
          throw const OnboardingException(
            'La création du compte Auth n’a pas démarré. Contactez le support.',
          );
        }
        if (code == 'patient_creation_unconfirmed') {
          throw const OnboardingException(
            'Création non confirmée. Vérifiez la liste des patients avant toute nouvelle tentative.',
          );
        }
      }

      throw const OnboardingException(
        'Operation non confirmee. Verifiez son etat.',
      );
    } on TimeoutException {
      throw const OnboardingException(
          'Délai dépassé. Le résultat n’est pas confirmé. Vérifiez le dossier avant de réessayer.');
    } on OnboardingException {
      rethrow;
    } catch (_) {
      throw const OnboardingException(
        'Connexion indisponible ou operation non confirmee.',
      );
    }
  }

  // Assistant medical uniquement.
  Future<CreatedPatientAccount> createPatient({
    required String fullName,
    required String cin,
    required String email,
  }) async {
    final actor = _requireUser();

    if (fullName.trim().length < 2 ||
        fullName.length > 160 ||
        !isValidPatientCin(cin) ||
        email.trim().isEmpty ||
        email.length > 254) {
      throw const OnboardingException(
        'Informations patient invalides.',
      );
    }

    final data = await _invoke(
      'create-patient',
      {
        'full_name': fullName.trim(),
        'cin': cin.trim(),
        'email': email.trim().toLowerCase(),
      },
      201,
    );

    _checkUser(actor);

    return CreatedPatientAccount.fromResponse(data);
  }

  Future<CreatedPatientAccount> reissuePatientCode({
    required String requestId,
  }) async {
    final actor = _requireUser();

    if (!_isUuid(requestId)) {
      throw const OnboardingException(
        'Informations patient invalides.',
      );
    }

    final data = await _invoke(
      'reissue-patient-code',
      {
        'request_id': requestId,
      },
      200,
    );

    _checkUser(actor);

    final result = CreatedPatientAccount.fromResponse(data);

    if (result.requestId.toLowerCase() != requestId.toLowerCase()) {
      throw const OnboardingException(
        'Réédition non confirmée : le dossier retourné ne correspond pas.',
      );
    }

    return result;
  }

  // Patient non connecte.
  Future<VerifiedPatientIdentity> verifyIdentity({
    required String email,
    required String fullName,
    required String cin,
    required String temporaryCode,
  }) async {
    if (client.auth.currentSession != null) {
      throw const OnboardingException(
        'Deconnectez le compte actuel avant activation.',
      );
    }

    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalizedEmail) ||
        fullName.trim().length < 2 ||
        fullName.length > 160 ||
        !RegExp(r'^[a-zA-Z0-9]{3,20}$').hasMatch(cin.trim()) ||
        !RegExp(r'^[0-9a-f]{32}$', caseSensitive: false)
            .hasMatch(temporaryCode.trim())) {
      throw const OnboardingException(
        'Informations de verification invalides.',
      );
    }

    final data = await _invoke(
      'verify-patient-identity',
      {
        'email': normalizedEmail,
        'full_name': fullName.trim(),
        'cin': cin.trim(),
        'code': temporaryCode.trim(),
      },
      200,
      authenticated: false,
    );

    if (client.auth.currentSession != null) {
      throw const OnboardingException(
        'La session a change pendant la verification.',
      );
    }

    return VerifiedPatientIdentity.fromResponse(data);
  }

  // Approbation finale par assistant medical.
  Future<String> approvePatient(String requestId) async {
    final actor = _requireUser();

    if (!_isUuid(requestId)) {
      throw const OnboardingException(
        'Demande invalide.',
      );
    }

    final Object? result;

    try {
      result = await client.rpc(
        'cardio_approve_patient',
        params: {'request_id': requestId},
      );
    } catch (_) {
      throw const OnboardingException(
        'Approbation refusee ou non confirmee.',
      );
    }

    _checkUser(actor);

    if (!_isUuid(result)) {
      throw const OnboardingException(
        'Approbation non confirmee.',
      );
    }

    return result as String;
  }

  // Patient apres confirmation email et creation du mot de passe.
  Future<void> activatePatient(
    VerifiedPatientIdentity proof,
  ) async {
    final actor = _requireUser();

    if (!_isUuid(proof.requestId) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(proof.activationToken)) {
      throw const OnboardingException(
        'Preuve d activation invalide.',
      );
    }

    final data = await _invoke(
      'activate-patient',
      {
        'activation_token': proof.activationToken,
      },
      200,
    );

    _checkUser(actor);

    if (data is! Map || data['status'] != 'activated') {
      throw const OnboardingException(
        'Activation non confirmee.',
      );
    }
  }
}
