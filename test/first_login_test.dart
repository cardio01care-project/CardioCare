import 'dart:convert';

import 'package:cardiocare/data/models.dart';
import 'package:cardiocare/main.dart';
import 'package:cardiocare/presentation/doctor/doctor_shell.dart';
import 'package:cardiocare/presentation/patient/patient_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final role in Role.values) {
    testWidgets('Premier accès depuis le formulaire ${role.name}',
        (tester) async {
      await initializeDateFormatting('fr_FR');
      await tester.binding.setSurfaceSize(const Size(1600, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final email = '${role.name}@example.test';
      const password = 'Test-password-42';
      var confirmed = false;
      Map<String, dynamic>? user;
      final auth = GoTrueClient(
        flowType: AuthFlowType.implicit,
        autoRefreshToken: false,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body);
          expect(body['email'], email);
          expect(body['password'], password);
          if (request.url.path.endsWith('/signup')) {
            expect(body['data']['role'], role.name);
            user = {
              'id': 'new-account',
              'aud': 'authenticated',
              'created_at': '2026-01-01T00:00:00Z',
              'email': email,
              'app_metadata': {},
              'user_metadata': body['data']
            };
            return http.Response(jsonEncode(user), 200);
          }
          expect(request.url.path.endsWith('/token'), isTrue);
          if (!confirmed) {
            return http.Response(
                '{"error_code":"email_not_confirmed","msg":"Email not confirmed"}',
                400);
          }
          return http.Response(
              jsonEncode({
                'access_token': 'test-token',
                'refresh_token': 'test-refresh',
                'expires_in': 3600,
                'token_type': 'bearer',
                'user': user
              }),
              200);
        }),
      );
      addTearDown(auth.dispose);
      await tester.pumpWidget(CardioCareApp(auth: auth));
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      if (role == Role.doctor) await tap(find.text('Médecin'));
      await tap(find.text('Créer un compte'));
      expect(find.byTooltip('Ajouter une photo de profil'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), email);
      await tester.enterText(fields.at(1), password);
      expect(tester.widget<TextField>(fields.at(1)).obscureText, isTrue);
      await tap(find.byTooltip('Afficher le mot de passe'));
      expect(tester.widget<TextField>(fields.at(1)).obscureText, isFalse);
      await tap(find.byTooltip('Masquer le mot de passe'));
      expect(tester.widget<TextField>(fields.at(1)).obscureText, isTrue);
      await tester.enterText(fields.at(2), 'Camille');
      final consents = find.byType(CheckboxListTile);
      for (var i = 0; i < consents.evaluate().length; i++) {
        await tap(consents.at(i));
      }
      await tap(find.text('Créer mon compte'));
      expect(user, isNotNull);
      expect(find.text('Connexion'), findsOneWidget);
      expect(find.textContaining('Consultez votre messagerie'), findsOneWidget);
      await tester.enterText(fields.at(0), email);
      await tester.enterText(fields.at(1), password);
      await tap(find.text('Se connecter'));
      expect(find.textContaining('Confirmez votre adresse'), findsOneWidget);
      confirmed = true;
      await tap(find.text('Se connecter'));
      expect(find.byType(role == Role.patient ? PatientShell : DoctorShell),
          findsOneWidget);
    });
  }
}
