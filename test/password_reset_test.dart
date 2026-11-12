import 'dart:convert';

import 'package:cardiocare/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final role in ['patient', 'doctor']) {
    testWidgets('Réinitialisation et retour à la connexion pour $role',
        (tester) async {
      await initializeDateFormatting('fr_FR');
      await tester.binding.setSurfaceSize(const Size(1600, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const email = 'patient@example.test';
      final user = {
        'id': 'account',
        'email': email,
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': {},
        'user_metadata': {'name': 'Camille', 'role': role}
      };
      final paths = <String>[];
      final auth = GoTrueClient(
          autoRefreshToken: false,
          flowType: AuthFlowType.implicit,
          httpClient: MockClient((req) async {
            final path = req.url.pathSegments.last;
            paths.add(path);
            if (path == 'recover') {
              expect(jsonDecode(req.body)['email'], email);
              expect(req.url.queryParameters['redirect_to'],
                  'cardiocare://reset-password');
              return http.Response('{}', 200);
            }
            if (path == 'verify') {
              return http.Response(
                  jsonEncode({
                    'access_token': 'test-token',
                    'refresh_token': 'refresh',
                    'expires_in': 3600,
                    'token_type': 'bearer',
                    'user': user
                  }),
                  200);
            }
            if (path == 'logout') return http.Response('{}', 200);
            expect(req.method, 'PUT');
            expect(jsonDecode(req.body)['password'], 'Nouveau-test-42');
            return http.Response(jsonEncode(user), 200);
          }));
      addTearDown(auth.dispose);
      await tester.pumpWidget(CardioCareApp(auth: auth));
      await tester.pumpAndSettle();
      if (role == 'doctor') await tester.tap(find.text('Médecin'));
      await tester.tap(find.text('Mot de passe oublié ?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), email);
      await tester.tap(find.text('Envoyer le lien'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Si un compte correspond'), findsOneWidget);
      await auth.verifyOTP(
          email: email, token: '123456', type: OtpType.recovery);
      await tester.pumpAndSettle();
      expect(find.text('Enregistrer le mot de passe'), findsOneWidget);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'Nouveau-test-42');
      await tester.enterText(fields.last, 'Nouveau-test-42');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pumpAndSettle();
      expect(paths, ['recover', 'verify', 'user']);
      expect(find.text('Enregistrer le mot de passe'), findsNothing);
      expect(find.text('Mot de passe mis à jour'), findsOneWidget);
      await tester.tap(find.text('Se reconnecter'));
      await tester.pumpAndSettle();
      expect(auth.currentSession, isNull);
      expect(find.text('Connexion'), findsOneWidget);
    });
  }
}
