import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/state/app_state.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cardiocare/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('Accès anonyme limité aux formulaires de compte', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = GoTrueClient(autoRefreshToken: false);
    addTearDown(auth.dispose);
    await tester.pumpWidget(CardioCareApp(auth: auth));
    await tester.pumpAndSettle();
    expect(find.text('Connexion'), findsOneWidget);
    expect(find.text('Accueil'), findsNothing);
    await tester.ensureVisible(find.text('Se connecter'));
    await tester.tap(find.text('Se connecter'));
    await tester.pump();
    expect(find.text('Saisissez votre mot de passe.'), findsOneWidget);
    await tester.ensureVisible(find.text('Créer un compte'));
    await tester.tap(find.text('Créer un compte'));
    await tester.pumpAndSettle();
    expect(find.text('Créer mon profil'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    expect(find.text('Espace patient'), findsOneWidget);
  });
  for (final role in const [Role.patient, Role.doctor]) {
    test('Inscription avec confirmation puis connexion ${role.name}', () async {
      const email = 'patient@example.test';
      const password = 'Test-password-42';
      final user = {
        'id': 'test-account',
        'aud': 'authenticated',
        'email': email,
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': {},
        'user_metadata': {'name': 'Camille', 'role': role.name},
      };
      final requests = <String>[];
      final auth = GoTrueClient(
        autoRefreshToken: false,
        flowType: AuthFlowType.implicit,
        httpClient: MockClient((request) async {
          final path = request.url.pathSegments.last;
          requests.add(path);
          if (path == 'logout') return http.Response('{}', 200);
          final body = jsonDecode(request.body);
          expect(body['email'], email);
          expect(body['password'], password);
          if (path == 'signup') {
            expect(body['data'], user['user_metadata']);
            return http.Response(jsonEncode(user), 200);
          }
          expect(request.url.queryParameters['grant_type'], 'password');
          return http.Response(
              jsonEncode({
                'access_token': 'test-token',
                'refresh_token': 'test-refresh',
                'token_type': 'bearer',
                'expires_in': 3600,
                'user': user,
              }),
              200);
        }),
      );
      addTearDown(auth.dispose);
      final state = AppState(auth);
      addTearDown(state.dispose);
      final connected = await state.register(
          email: email, password: password, name: 'Camille', role: role);
      expect(connected, isFalse);
      expect(state.user, isNull);
      await state.signIn(email, password, role);
      expect(state.user?.role, role);
      expect(state.user?.id, 'test-account');
      final restored = AppState(auth);
      expect(restored.user?.role, role);
      restored.dispose();
      await state.signOut();
      expect(state.user, isNull);
      final other = role == Role.patient ? Role.doctor : Role.patient;
      await expectLater(state.signIn(email, password, other), throwsException);
      expect(state.user, isNull);
      expect(auth.currentSession, isNull);
      expect(requests, ['signup', 'token', 'logout', 'token', 'logout']);
    });
  }
}
