import '../data/auth/password_rules.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_config.dart';
import '../data/api.dart';
import '../data/local/authorized_reads.dart';
import '../data/local/local_db.dart';
import '../data/auth/account_access.dart';
import '../data/auth/offline_grant_service.dart';
import '../data/auth/offline_grant.dart';
import '../data/models.dart';

class _LoginRefusal implements Exception {
  const _LoginRefusal(this.message);

  final String message;
}

class AppState extends ChangeNotifier {
  AppState(
    this._auth, {
    SupabaseClient? client,
    OfflineGrantService? offlineGrants,
    this.offlineRecheckInterval = const Duration(seconds: 30),
  })  : _server = client,
        _offlineGrants = offlineGrants {
    unawaited(_restore());
    _subscription = _auth?.onAuthStateChange.listen((event) {
      if (_disposed) return;
      final current = _auth.currentSession;
      if (event.session?.accessToken != current?.accessToken) return;
      // A password-only update keeps the verified session and its navigation.
      if (event.event == AuthChangeEvent.userUpdated &&
          _passwordUpdateToken != null &&
          current?.accessToken == _passwordUpdateToken &&
          _verifiedSession?.accessToken == _passwordUpdateToken &&
          current?.user.id == _user?.id) return;

      if (event.event == AuthChangeEvent.signedOut ||
          event.event == AuthChangeEvent.passwordRecovery) {
        unawaited(_clearOfflineSafely());
      }
      if (event.event == AuthChangeEvent.passwordRecovery && current != null) {
        if (_logout != null) return;
        _recoveryUser = current.user.id;
        recoveryLinkFailed = false;
        _deny();
      }
      if (_operation == null && !_locked) unawaited(_restore());
    }, onError: (Object error) {
      if (_disposed) return;
      // Keep the already verified, unexpired in-memory grant during a network
      // outage. Cold starts still require an independent authorization check.
      if (_isOfflineTransportError(error) ||
          (_isNetworkError(error) && user != null)) {
        return;
      }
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
      if (_operation == null && !_locked) unawaited(_restore());
    });
  }

  final GoTrueClient? _auth;
  StreamSubscription<AuthState>? _subscription;
  final SupabaseClient? _server;
  final OfflineGrantService? _offlineGrants;
  final Duration offlineRecheckInterval;
  Completer<void>? _operation;
  Future<void>? _logout;
  bool _locked = false, _disposed = false;
  bool _restoringInitialSession = true;
  int _startupRestoreAttempt = 0;

  bool get restoringInitialSession => _restoringInitialSession;

  int _generation = 0;
  Timer? _expiry, _retry;
  AccountAccess? _access;
  OfflineGrant? _offlineAccess;
  Session? _verifiedSession;
  bool get isOfflineAuthorized {
    final grant = _offlineAccess;

    return grant != null &&
        !grant.isExpired &&
        !_disposed &&
        !_locked &&
        !recoveringPassword &&
        !recoveryLinkFailed &&
        grant.userId == _auth?.currentUser?.id &&
        grant.userId == _auth?.currentSession?.user.id;
  }

  int? get permissionsVersion =>
      _access?.version ??
      (isOfflineAuthorized ? _offlineAccess?.permissionsVersion : null);

  int? get authorizedGeneration =>
      _access != null || isOfflineAuthorized ? _generation : null;

  Future<void> _clearOfflineGrant() async {
    await _offlineGrants?.clear();
  }

  Future<void> _clearOfflineSafely() async {
    try {
      await _clearOfflineGrant();
    } catch (_) {
      debugPrint('Suppression du grant indisponible.');
    }
  }

  Future<void> _refreshOfflineGrant(
    Session session,
    AccountAccess access,
    int generation,
  ) async {
    final service = _offlineGrants;
    if (service == null) return;

    bool stillAuthorized() =>
        _current(session, generation) &&
        identical(_access, access) &&
        !recoveringPassword;

    if (!stillAuthorized()) return;

    try {
      // Politique conservative : remplacer un ancien grant
      // seulement apres une verification officielle en ligne.
      await service.clear();

      if (!stillAuthorized()) return;

      await service.refresh(
        accessToken: session.accessToken,
        userId: access.id,
        role: access.role,
        permissionsVersion: access.version,
        stillAuthorized: stillAuthorized,
      );
    } catch (_) {
      debugPrint('Renouvellement du grant indisponible.');
    }
  }

  void _deny() {
    _generation++;
    _expiry?.cancel();
    _retry?.cancel();
    _access = null;
    _offlineAccess = null;
    _verifiedSession = null;
    _user = null;
    _clearLink();
    if (!_disposed) notifyListeners();
  }

  Future<Completer<void>> _begin() async {
    if (_disposed || _operation != null || _logout != null) {
      throw Exception('Une opération est déjà en cours.');
    }
    _locked = false;
    final op = _operation = Completer<void>();
    _deny();

    final generation = _generation;

    try {
      await _clearOfflineGrant();

      if (_disposed || _locked || generation != _generation) {
        throw Exception('Operation interrompue.');
      }

      return op;
    } catch (_) {
      _end(op);
      rethrow;
    }
  }

  void _end(Completer<void> op) {
    _operation = null;
    op.complete();
  }

  bool _current(Session session, int generation) =>
      !_disposed &&
      !_locked &&
      generation == _generation &&
      session.accessToken == _auth?.currentSession?.accessToken &&
      session.user.id == _auth?.currentUser?.id &&
      session.expiresAt != null &&
      session.expiresAt! * 1000 > DateTime.now().millisecondsSinceEpoch;

  bool _sameSession(Session session, int generation) =>
      !_disposed &&
      !_locked &&
      !recoveringPassword &&
      !recoveryLinkFailed &&
      generation == _generation &&
      session.user.id == _auth?.currentUser?.id &&
      session.accessToken == _auth?.currentSession?.accessToken;

  static bool _isOfflineTransportError(Object error) {
    if (error is AuthRetryableFetchException) {
      return error.statusCode == null || error.statusCode == '0';
    }

    return error is http.ClientException || error is TimeoutException;
  }

  /// Bind a reader to this generation. Going offline never refreshes Auth.
  AuthorizedReads medicalReads(LocalDb db) {
    final actor = user!;
    final generation = _generation;
    final version = permissionsVersion!;
    bool current() => generation == authorizedGeneration &&
        user?.id == actor.id && user?.role == actor.role &&
        version == permissionsVersion;
    return AuthorizedReads(db, actor.id, actor.role, version,
      project: _server!.rest.url,
      current: current, offline: () => current() && isOfflineAuthorized,
      verify: () => canSync(actor.id,version),
      restore: (error) async {
        if (!current() || !transportFailure(error)) return false;
        if (isOfflineAuthorized) return true;
        final session = _verifiedSession;
        if (session == null || !_current(session,generation)) return false;
        return await _restoreOffline(session,generation) && current();
      },
    );
  }

  Future<bool> _restoreOffline(
    Session session,
    int generation,
  ) async {
    final service = _offlineGrants;

    if (service == null || !_sameSession(session, generation)) {
      return false;
    }

    try {
      final grant = await service.restore(
        userId: session.user.id,
      );

      if (grant == null ||
          grant.isExpired ||
          (_access != null && (grant.role != _access!.role ||
              grant.permissionsVersion != _access!.version ||
              !_current(session, generation))) ||
          !_sameSession(session, generation)) {
        return false;
      }

      _access = null;
      _verifiedSession = null;
      _clearLink();
      _offlineAccess = grant;

      _user = _profile(session, grant.role);
      _scheduleOfflineRecheck(generation);

      _expiry?.cancel();

      _expiry = Timer(
        grant.expiresAt.difference(
          DateTime.now().toUtc(),
        ),
        () {
          if (_generation == generation) {
            _deny();
            unawaited(_restore());
          }
        },
      );

      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _scheduleOfflineRecheck(int generation) {
    _retry?.cancel();

    if (!isOfflineAuthorized || generation != _generation) {
      return;
    }

    _retry = Timer(
      offlineRecheckInterval,
      () => unawaited(
        _revalidateOffline(generation),
      ),
    );
  }

  Future<void> _revalidateOffline(int generation) async {
    if (_disposed || generation != _generation) {
      return;
    }

    if (_offlineAccess?.isExpired == true) {
      _deny();
      await _clearOfflineSafely();
      return;
    }
    if (!isOfflineAuthorized || generation != _generation) {
      return;
    }

    final initial = _auth?.currentSession;
    final server = _server;

    if (initial == null ||
        server == null ||
        !identical(server.auth, _auth) ||
        !_sameSession(initial, generation)) {
      return;
    }

    var session = initial;

    try {
      if (!_current(session, generation)) {
        final result = await _auth!.refreshSession();
        final updated = result.session;

        if (_disposed || _locked || generation != _generation) {
          return;
        }

        if (updated == null ||
            updated.user.id != initial.user.id ||
            !_sameSession(updated, generation)) {
          _deny();
          await _clearOfflineSafely();
          return;
        }

        session = updated;
      }

      final access = await AccountAccess.verify(
        server,
        session,
      );

      if (!_sameSession(session, generation)) {
        return;
      }

      if (access == null) {
        _deny();
        await _clearOfflineSafely();
        return;
      }

      if (!_current(session, generation)) {
        _scheduleOfflineRecheck(generation);
        return;
      }

      _acceptOnline(session, access, generation);
    } catch (error) {
      if (!_sameSession(session, generation)) {
        return;
      }

      if (_isOfflineTransportError(error)) {
        _scheduleOfflineRecheck(generation);
        return;
      }

      _deny();
      await _clearOfflineSafely();
    }
  }

  Future<void> _restore() async {
    if (_disposed || _locked) return;

    final attempt = _restoringInitialSession ? ++_startupRestoreAttempt : null;
    try {
      await _restoreSession();
    } finally {
      if (!_disposed && attempt != null && attempt == _startupRestoreAttempt) {
        _restoringInitialSession = false;
        notifyListeners();
      }
    }
  }

  Future<void> _restoreSession() async {
    final initialSession = _auth?.currentSession;

    if (_recoveryUser != initialSession?.user.id) {
      _recoveryUser = null;
    }

    _deny();

    if (initialSession == null || recoveringPassword || recoveryLinkFailed) {
      return;
    }

    var session = initialSession;
    final generation = _generation;

    try {
      if (!_current(session, generation)) {
        final refreshed = await _auth!.refreshSession();
        final updated = refreshed.session;

        if (updated == null ||
            updated.user.id != initialSession.user.id ||
            !_sameSession(updated, generation)) {
          return;
        }

        session = updated;
      }

      final authorized = await _authorize(
        session,
        generation,
      );

      if (!authorized && _sameSession(session, generation)) {
        await _clearOfflineSafely();
      }
    } catch (error) {
      if (!_sameSession(session, generation)) {
        return;
      }

      if (!_isOfflineTransportError(error)) {
        await _clearOfflineSafely();
        return;
      }

      final restored = await _restoreOffline(
        session,
        generation,
      );

      if (!restored && _sameSession(session, generation)) {
        _retry = Timer(
          const Duration(seconds: 30),
          () => unawaited(_restore()),
        );
      }
    }
  }

  Future<bool> _authorize(Session session, int generation,
      {Role? expected, bool passwordSignIn = false}) async {
    final server = _server;
    if (server == null ||
        !identical(server.auth, _auth) ||
        !_current(session, generation) ||
        recoveringPassword) return false;
    AccountAccess? access;
    bool? emailVerified;

    try {
      if (passwordSignIn) {
        final result = await AccountAccess.verifyForLogin(server, session);
        access = result.access;
        emailVerified = result.emailVerified;
      } else {
        access = await AccountAccess.verify(server, session);
      }
    } catch (error) {
      if (_current(session, generation) && !_isNetworkError(error)) {
        await _clearOfflineGrant();
      }
      rethrow;
    }

    if (!_current(session, generation) || recoveringPassword) {
      return false;
    }

    if (access == null || (expected != null && access.role != expected)) {
      await _clearOfflineGrant();
      if (passwordSignIn &&
          _current(session, generation) &&
          !recoveringPassword) {
        if (emailVerified == false) {
          throw const _LoginRefusal('Votre e-mail n’est pas vérifié.');
        }
        if (access != null) {
          final label = switch (access.role) {
            Role.patient => 'Patient',
            Role.doctor => 'Médecin',
            Role.secretary => 'Assistant médical',
          };
          throw _LoginRefusal(
            'Votre compte est rattaché au rôle $label. Sélectionnez ce rôle pour vous connecter.',
          );
        }
        if (emailVerified == true) {
          throw const _LoginRefusal(_unavailableLogin);
        }
      }
      return false;
    }
    _acceptOnline(session, access, generation);
    return true;
  }

  void _acceptOnline(
    Session session,
    AccountAccess access,
    int generation,
  ) {
    final onlineGeneration =
        _offlineAccess == null ? generation : ++_generation;

    _retry?.cancel();
    _expiry?.cancel();

    if (_access?.id != access.id || _access?.version != access.version ||
        _access?.role != access.role) {
      _clearLink();
    }
    _offlineAccess = null;
    _verifiedSession = session;
    _access = access;
    _user = _profile(session, access.role);

    _expiry = Timer(
      DateTime.fromMillisecondsSinceEpoch(
        session.expiresAt! * 1000,
      ).difference(DateTime.now()),
      () {
        if (_generation == onlineGeneration) {
          unawaited(_restore());
        }
      },
    );

    notifyListeners();

    unawaited(
      _refreshOfflineGrant(
        session,
        access,
        onlineGeneration,
      ),
    );
  }

  Future<bool> canSync(String id, int version) async {
    final session = _auth?.currentSession;
    final generation = _generation;
    if (session == null ||
        _verifiedSession?.accessToken != session.accessToken ||
        !_current(session, generation) ||
        _access?.id != id ||
        permissionsVersion != version) return false;
    AccountAccess? fresh;
    try {
      fresh = await AccountAccess.verify(_server!, session);
    } catch (error) {
      if (_current(session, generation) && !_isNetworkError(error)) {
        _deny();
        await _clearOfflineGrant();
      }
      rethrow;
    }
    if (!_current(session, generation)) return false;
    if (fresh?.id != id ||
        fresh?.role != _access?.role ||
        fresh?.version != version) {
      _deny();
      final revokedGeneration = _generation;

      await _clearOfflineGrant();

      if (!_disposed && !_locked && revokedGeneration == _generation) {
        unawaited(_restore());
      }

      return false;
    }
    return true;
  }

  String? _recoveryUser;
  bool recoveryLinkFailed = false;
  void dismissLinkError() {
    recoveryLinkFailed = false;
    notifyListeners();
  }

  bool get recoveringPassword => _recoveryUser != null;
  UserProfile? _user;
  UserProfile? get user {
    final verified = _verifiedSession;
    return
            isOfflineAuthorized ||
            (verified != null && _current(verified, _generation))
        ? _user
        : null;
  }

  bool photoSaveFailed = false;
  DoctorLink link = const DoctorLink(LinkStatus.none);
  bool linkVerified = false;
  Object? _linkRequest;
  bool get linkLoading => _linkRequest != null && !linkVerified;

  void _clearLink() {
    _linkRequest = null;
    linkVerified = false;
    link = const DoctorLink(LinkStatus.none);
  }

  // Les informations de santé du formulaire restent dans la démo en mémoire.

  GoTrueClient get _client {
    return _auth ??
        (throw Exception('Supabase doit être configuré pour se connecter.'));
  }

  UserProfile _profile(Session session, Role role) {
    final account = session.user;
    final data = account.userMetadata ?? {};
    return UserProfile(
        id: account.id,
        role: role,
        name: data['name'] is String
            ? data['name'] as String
            : account.email ?? '',
        specialty:
            data['specialty'] is String ? data['specialty'] as String : null);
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
      'Connexion Internet nécessaire pour vérifier les autorisations.';
  static const _invalidLogin = 'E-mail ou mot de passe incorrect.';
  static const _unavailableLogin =
      'Impossible d’accéder au compte. Vérifiez vos informations ou contactez le support.';

  Future<void> signIn(String email, String pass, Role role) async {
    final error = passwordError(pass);
    if (error != null) throw Exception(error);
    if (email.trim().isEmpty)
      throw Exception('Saisissez votre adresse e-mail.');
    final op = await _begin();
    final generation = _generation;
    final previousToken = _auth?.currentSession?.accessToken;
    Session? attempt;
    try {
      final result =
          await _client.signInWithPassword(email: email.trim(), password: pass);
      attempt = result.session;
      if (attempt == null ||
          !await _authorize(attempt, generation,
              expected: role, passwordSignIn: true)) {
        throw Exception(_invalidLogin);
      }
    } catch (e) {
      final current = _auth?.currentSession;
      final ownsSession = current == null ||
          current.accessToken == (attempt?.accessToken ?? previousToken);
      if (ownsSession && !_disposed) {
        _locked = true;
        _deny();
        if (_logout == null && current != null) {
          try {
            await _client.signOut(scope: SignOutScope.local);
          } catch (_) {
            // Access is already denied. Keep the original login failure.
            debugPrint('Nettoyage de la session refusée incomplet.');
          }
        }
      } else if (!_disposed && _logout == null) {
        unawaited(_restore());
      }
      if (_isNetworkError(e)) throw Exception(_offlineMessage);
      if (e is _LoginRefusal) throw Exception(e.message);
      throw Exception(_invalidLogin);
    } finally {
      _end(op);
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
    if (role == Role.secretary) {
      throw Exception('Le compte assistant doit être créé par un médecin.');
    }
    if (role == Role.doctor) {
      throw Exception(
          'Le compte médecin doit être créé par un administrateur autorisé.');
    }
    throw Exception('Le compte patient doit etre cree par un assistant medical.');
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
    final op = await _begin();
    try {
      final result = await _client.verifyOTP(
          email: email.trim(), token: code, type: OtpType.recovery);
      final session = result.session;
      if (session == null ||
          _disposed ||
          _locked ||
          session.accessToken != _client.currentSession?.accessToken) {
        throw Exception('Demandez un nouveau code.');
      }
      _recoveryUser = session.user.id;
      recoveryLinkFailed = false;
      _deny();
    } on AuthException catch (e) {
      throw _message(e);
    } finally {
      _end(op);
    }
  }

  String? _passwordUpdateToken;

  static String? validateNewPassword(String password) => passwordError(password);

  Future<void> changePassword(String oldPassword, String password) async {
    final error = validateNewPassword(password);
    if (error != null) throw StateError(error);
    final session = _client.currentSession;
    final email = session?.user.email;
    final generation = _generation;
    if (session == null || email == null || isOfflineAuthorized ||
        user?.id != session.user.id || _passwordUpdateToken != null) {
      throw StateError('Session indisponible');
    }
    // Verify independently even when Auth does not require current_password.
    final verifier = GoTrueClient(
      url: '${AppConfig.current.url}/auth/v1',
      headers: {'apikey': AppConfig.current.publishableKey},
      autoRefreshToken: false,
    );
    try {
      final proof = await verifier.signInWithPassword(email: email, password: oldPassword);
      if (proof.session?.user.id != session.user.id) {
        throw StateError('Session non confirmée');
      }
      await verifier.signOut(scope: SignOutScope.local);
    } finally {
      verifier.dispose();
    }
    if (!_current(session, generation) || user?.id != session.user.id ||
        isOfflineAuthorized || _passwordUpdateToken != null) {
      throw StateError('Session modifiée');
    }
    _passwordUpdateToken = session.accessToken;
    try {
      final result = await _client.updateUser(
        UserAttributes(password: password, currentPassword: oldPassword),
      );
      if (result.user?.id != session.user.id) throw StateError('Session modifiée');
    } finally {
      _passwordUpdateToken = null;
    }
  }

  Future<void> finishPasswordReset(String password) async {
    final error = passwordError(password);
    if (error != null) throw Exception(error);
    if (_recoveryUser == null || _client.currentUser?.id != _recoveryUser) {
      throw Exception('Demandez un nouveau code de réinitialisation.');
    }
    final op = await _begin();
    try {
      await _client.updateUser(UserAttributes(password: password));
    } on AuthException catch (e) {
      throw _message(e);
    } finally {
      _end(op);
    }
  }

  Future<void> refreshLink(CardioApi api) async {
    final generation = _generation;
    final id = user?.id;
    final version = permissionsVersion;
    if (_disposed || id == null || version == null || isOfflineAuthorized ||
        _linkRequest != null) return;
    final request = Object();
    _linkRequest = request;
    notifyListeners();
    DoctorLink? updated;
    try {
      updated = await api.myLink();
    } catch (_) {
      // An unconfirmed read must not be shown as an absent link.
    }
    if (_disposed || _linkRequest != request) return;
    _linkRequest = null;
    if (updated == null || generation != _generation || id != user?.id ||
        version != permissionsVersion || isOfflineAuthorized) {
      _clearLink();
    } else {
      link = updated;
      linkVerified = true;
    }
    notifyListeners();
  }

  Future<void> signOut() {
    final pending = _logout;
    if (pending != null) return pending;
    _locked = true;
    _recoveryUser = null;
    recoveryLinkFailed = false;
    _deny();
    return _logout = _finishLogout().whenComplete(() => _logout = null);
  }

  Future<void> _finishLogout() async {
    final operation = _operation;
    try {
      try {
        await _clearOfflineGrant();
      } finally {
        if (_auth?.currentSession != null) {
          await _client.signOut(scope: SignOutScope.local);
        }
      }
    } finally {
      // An earlier sign-in may finish after the initial local sign-out.
      if (operation != null) {
        await operation.future;
        if (_auth?.currentSession != null) {
          await _client.signOut(scope: SignOutScope.local);
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _deny();
    _subscription?.cancel();
    super.dispose();
  }
}
