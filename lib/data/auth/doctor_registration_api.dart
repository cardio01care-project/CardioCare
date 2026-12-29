import 'package:supabase_flutter/supabase_flutter.dart';

class DoctorRegistrationApi {
  const DoctorRegistrationApi(this.client);

  final SupabaseClient client;

  Future<void> apply({
    required String email,
    required String name,
    required String specialty,
    required String orderNumber,
  }) async {
    await _request({
      'action': 'apply',
      'email': email,
      'name': name,
      'specialty': specialty,
      'order_number': orderNumber,
    }, 202, 'pending');
  }

  Future<void> resend(String email) async {
    await _request({'action': 'resend', 'email': email}, 202, 'pending');
  }

  Future<String> verify(String email, String code, String password) async {
    final data = await _request({
      'action': 'verify_email',
      'email': email,
      'code': code,
      'password': password,
    }, 200, 'pending_review');
    final id = data['user_id'];
    if (id is! String ||
        !RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$', caseSensitive: false)
            .hasMatch(id)) {
      throw const DoctorRegistrationException('Vérification non confirmée.');
    }
    return id;
  }

  Future<Map<dynamic, dynamic>> _request(
      Map<String, dynamic> body, int expectedStatus, String expectedState) async {
    try {
      final response = await client.functions
          .invoke('register-doctor', body: body)
          .timeout(const Duration(seconds: 25));
      final data = response.data;
      if (response.status == expectedStatus &&
          data is Map && data['status'] == expectedState) {
        return data;
      }
    } on FunctionException catch (error) {
      if (expectedStatus == 200 && error.status == 400) {
        throw const DoctorRegistrationException(
            'Code invalide, expiré ou indisponible. Demandez un nouveau code.');
      }
    } catch (_) {
      // Never show upstream response bodies.
    }
    throw const DoctorRegistrationException(
        'Service indisponible. Réessayez plus tard.');
  }
}

class DoctorRegistrationException implements Exception {
  const DoctorRegistrationException(this.message);
  final String message;
}
