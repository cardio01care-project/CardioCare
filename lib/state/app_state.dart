import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/api.dart';
import '../data/profile_photo.dart';
import '../data/models.dart';

class AppState extends ChangeNotifier {
  AppState(this._auth) {
    _applySession(_auth?.currentSession);
    _subscription = _auth?.onAuthStateChange.listen((event) {
      if (event.event == AuthChangeEvent.passwordRecovery &&
          event.session != null) {
        _recoveryUser = event.session!.user.id;
        recoveryLinkFailed = false;
      }
      if (!_submitting) _applySession(_auth.currentSession);
    }, onError: (Object error) {
      if (error is AuthException &&
          (error.code == 'access_denied' ||
              error.code == 'otp_expired' ||
              error.statusCode == 'otp_expired' ||
              error.code == 'bad_code_verifier' ||
              error.code == 'flow_state_expired' ||
              error.code == 'flow_state_not_found' ||
              error.message.contains('Code verifier could not be found'))) {
        recoveryLinkFailed = true;
      }
      if (!_submitting) _applySession(_auth.currentSession);
    });
  }

  final GoTrueClient? _auth;
  StreamSubscription<AuthState>? _subscription;
  bool _submitting = false;
  String? _recoveryUser;
  bool recoveryLinkFailed = false;
  void dismissLinkError() {
    recoveryLinkFailed = false;
    notifyListeners();
  }

  bool get recoveringPassword => _recoveryUser != null;
  UserProfile? user;
  bool photoSaveFailed = false;
  DoctorLink link = const DoctorLink(LinkStatus.none);
  // Les informations de santé du formulaire restent dans la démo en mémoire.
  final _patientDetails = <String, UserProfile>{};

  GoTrueClient get _client =>
      _auth ??
      (throw Exception('Supabase doit être configuré pour se connecter.'));

  UserProfile? _profile(Session? session) {
    // Une session dont le jeton d'accès a expiré reste valable hors ligne :
    // Supabase le renouvelle tout seul au retour d'Internet (et si le compte
    // a été révoqué, l'événement « signedOut » nous déconnecte alors).
    if (session == null) return null;
    final account = session.user;
    final data = account.userMetadata ?? {};
    final role = Role.values.where((r) => r.name == data['role']).firstOrNull;
    if (role == null) return null;
    final details = _patientDetails[account.id];
    return UserProfile(
        id: account.id,
        role: role,
        name: data['name'] as String? ?? account.email ?? '',
        specialty: data['specialty'] as String?,
        age: details?.age,
        sex: details?.sex,
        conditions: details?.conditions ?? const []);
  }

  /// Aperçu sans compte (mode debug uniquement) : permet de voir un espace
  /// pendant le développement, avant que le backend crée de vrais comptes.
  bool _demo = false;
  void enterDemo(Role role) {
    if (!kDebugMode) return;
    _demo = true;
    link = const DoctorLink(LinkStatus.none);
    user = UserProfile(
        id: 'demo-${role.name}', name: 'Compte démo', role: role);
    notifyListeners();
  }

  void _applySession(Session? session) {
    if (_demo) return;
    if (_recoveryUser != session?.user.id) _recoveryUser = null;
    final profile = recoveringPassword ? null : _profile(session);
    if (profile?.id != user?.id) link = const DoctorLink(LinkStatus.none);
    user = profile;
    notifyListeners();
  }

  /// Vrai si l'erreur vient d'un problème de réseau (pas d'Internet).
  static bool _isNetworkError(Object e) {
    if (e is AuthRetryableFetchException) return true;
    final s = e.toString();
    return s.contains('SocketException') ||
        s.contains('ClientException') ||
        s.contains('Failed host lookup') ||
        s.contains('TimeoutException');
  }

  static const _offlineMessage =
      'Pas de connexion Internet. La première connexion nécessite Internet ; '
      'ensuite, vous restez connecté même hors ligne.';

  Future<void> signIn(String email, String pass, Role role) async {
    if (pass.isEmpty) throw Exception('Saisissez votre mot de passe.');
    if (email.trim().isEmpty)
      throw Exception('Saisissez votre adresse e-mail.');
    _submitting = true;
    try {
      final result =
          await _client.signInWithPassword(email: email.trim(), password: pass);
      if (_profile(result.session)?.role != role) {
        await _client.signOut(scope: SignOutScope.local);
        throw Exception('Ce compte ne correspond pas au rôle sélectionné.');
      }
      _applySession(result.session);
    } on AuthException catch (e) {
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      throw _message(e);
    } catch (e) {
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      rethrow;
    } finally {
      _submitting = false;
    }
  }

  Future<bool> register(
      {required String email,
      required String password,
      required Role role,
      required String name,
      int? age,
      String? sex,
      List<String> conditions = const [],
      Uint8List? photo,
      String? specialty}) async {
    _submitting = true;
    try {
      final result = await _client.signUp(
          email: email.trim(),
          password: password,
          data: {
            'name': name,
            'role': role.name,
            if (specialty != null) 'specialty': specialty
          });
      final id = result.user?.id;
      photoSaveFailed = false;
      if (photo != null && id != null) {
        try {
          await ProfilePhoto.save(id, photo);
        } catch (_) {
          photoSaveFailed = true;
        }
      }
      if (role == Role.patient && id != null) {
        _patientDetails[id] = UserProfile(
            id: id,
            name: name,
            role: role,
            age: age,
            sex: sex,
            conditions: List.of(conditions));
      }
      _applySession(result.session);
      return user != null;
    } on AuthException catch (e) {
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      throw _message(e);
    } catch (e) {
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      rethrow;
    } finally {
      _submitting = false;
    }
  }

  Exception _message(AuthException e) => Exception(switch (e.code) {
        'invalid_credentials' => 'E-mail ou mot de passe incorrect.',
        'email_not_confirmed' =>
          'Confirmez votre adresse e-mail avant de vous connecter.',
        'otp_expired' =>
          'Code incorrect ou expiré. Vérifiez le code ou demandez-en un nouveau.',
        'weak_password' => 'Choisissez un mot de passe plus robuste.',
        'over_email_send_rate_limit' =>
          'La limite d’envoi d’e-mails du projet est atteinte. Réessayez plus tard.',
        'over_request_rate_limit' => 'Patientez avant de réessayer.',
        _ => e.message,
      });

  Future<void> resetPassword(String email) async {
    if (email.trim().isEmpty)
      throw Exception('Saisissez votre adresse e-mail.');
    try {
      await _client.resetPasswordForEmail(email.trim());
    } on AuthException catch (e) {
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      throw _message(e);
    } catch (e) {
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      rethrow;
    }
  }

  Future<void> verifyResetCode(String email, String code) async {
    _submitting = true;
    try {
      final result = await _client.verifyOTP(
          email: email.trim(), token: code, type: OtpType.recovery);
      final session = result.session;
      if (session == null || session.user.id != _client.currentUser?.id) {
        throw Exception('Demandez un nouveau code.');
      }
      _recoveryUser = session.user.id;
      recoveryLinkFailed = false;
      _applySession(session);
    } on AuthException catch (e) {
      throw _message(e);
    } finally {
      _submitting = false;
    }
  }

  Future<void> finishPasswordReset(String password) async {
    if (_recoveryUser == null || _client.currentUser?.id != _recoveryUser) {
      throw Exception('Demandez un nouveau code de réinitialisation.');
    }
    try {
      await _client.updateUser(UserAttributes(password: password));
    } on AuthException catch (e) {
      throw _message(e);
    }
  }

  Future<void> refreshLink(CardioApi api) async {
    final id = user?.id;
    final updated = await api.myLink();
    if (id != user?.id) return;
    link = updated;
    notifyListeners();
  }

  Future<void> signOut() async {
    if (_demo) {
      _demo = false;
      user = null;
      notifyListeners();
      return;
    }
    await _client.signOut(scope: SignOutScope.local);
    _applySession(null);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
