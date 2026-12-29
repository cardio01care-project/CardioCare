import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/app_config.dart';

/// Création du compte « Assistant médical » par le médecin.
///
/// Passe par la fonction Edge `create-secretary` (supabase/functions) : le
/// client ne peut pas appeler `signUp` sans déconnecter le médecin, et la
/// clé `service_role` ne doit jamais se trouver dans l'application.
class SecretaryAccounts {
  const SecretaryAccounts(this.client);
  final SupabaseClient? client;

  /// Retourne true si le serveur a confirmé la demande d’envoi du code.
  Future<bool> create({required String name, required String email}) async {
    if (!AppConfig.current.secretaryEnabled) {
      throw Exception(
          'Activation assistant non disponible dans cette version.');
    }

    final c = client;
    if (c == null) {
      throw Exception('Service indisponible : Supabase n’est pas configuré.');
    }
    try {
      final result = await c.functions
          .invoke('create-secretary', body: {'name': name, 'email': email});
      if (result.status != 201 ||
          result.data?['status'] != 'pending_activation') {
        throw StateError('Réponse inattendue');
      }
      return result.data?['delivery_status'] == 'sent';
    } on FunctionException catch (e) {
      final d = e.details;
      final msg = d is Map && d['error'] is String
          ? d['error'] as String
          : 'Création impossible. Réessayez.';
      throw Exception(msg);
    } catch (e) {
      final s = e.toString();
      if (s.contains('SocketException') || s.contains('ClientException')) {
        throw Exception(
            'Pas de connexion Internet. Réessayez une fois connecté.');
      }
      throw Exception('Création non confirmée. Faites vérifier la demande.');
    }
  }
}
