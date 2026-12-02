import 'package:supabase_flutter/supabase_flutter.dart';

/// Création du compte « Assistant médical » par le médecin.
///
/// Passe par la fonction Edge `create-secretary` (supabase/functions) : le
/// client ne peut pas appeler `signUp` sans déconnecter le médecin, et la
/// clé `service_role` ne doit jamais se trouver dans l'application.
class SecretaryAccounts {
  const SecretaryAccounts(this.client);
  final SupabaseClient? client;

  Future<void> create(
      {required String name,
      required String email,
      required String password}) async {
    final c = client;
    if (c == null) {
      throw Exception('Service indisponible : Supabase n’est pas configuré.');
    }
    try {
      await c.functions.invoke('create-secretary',
          body: {'name': name, 'email': email, 'password': password});
    } on FunctionException catch (e) {
      final d = e.details;
      final msg = d is Map && d['error'] is String
          ? d['error'] as String
          : 'Création impossible. Réessayez.';
      throw Exception(msg);
    } catch (e) {
      final s = e.toString();
      if (s.contains('SocketException') || s.contains('ClientException')) {
        throw Exception('Pas de connexion Internet. Réessayez une fois connecté.');
      }
      rethrow;
    }
  }
}
