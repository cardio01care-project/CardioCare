import 'package:cardiocare/main.dart';
import 'package:cardiocare/presentation/secretary/secretary_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('Le rôle Assistant médical est proposé, sans création de compte',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = GoTrueClient(autoRefreshToken: false);
    addTearDown(auth.dispose);
    await tester.pumpWidget(CardioCareApp(auth: auth));
    await tester.pumpAndSettle();
    expect(find.text('Créer un compte'), findsOneWidget);
    await tester.ensureVisible(find.text('Assistant médical'));
    await tester.tap(find.text('Assistant médical'));
    await tester.pumpAndSettle();
    expect(find.text('Créer un compte'), findsNothing);
    expect(find.text('Votre compte est créé par votre médecin.'),
        findsOneWidget);
    expect(find.byType(SecretaryShell), findsNothing);
  });

  testWidgets('Aperçu démo : les écrans de l’assistant médical s’affichent',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = GoTrueClient(autoRefreshToken: false);
    addTearDown(auth.dispose);
    await tester.pumpWidget(CardioCareApp(auth: auth));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Assistant médical'));
    await tester.tap(find.text('Assistant médical'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Aperçu de l’espace'));
    await tester.pumpAndSettle();
    expect(find.byType(SecretaryShell), findsOneWidget);
    expect(find.text('Créer un compte patient'), findsOneWidget);
    expect(find.textContaining('Rendez-vous'), findsNothing);
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Demandes')));
    await tester.pumpAndSettle();
    expect(find.text('Demandes d’association'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Alertes')));
    await tester.pumpAndSettle();
    expect(find.text('Informer le médecin'), findsWidgets);
  });
}
