

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Stockage sécurisé de la session Supabase.
class SecureLocalStorage extends LocalStorage {
  static const FlutterSecureStorage _storage =
      FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false));

  @override
  Future<void> initialize() async {
    // Aucune initialisation supplémentaire nécessaire.
  }

  @override
  Future<bool> hasAccessToken() async {
    return await _storage.containsKey(
      key: supabasePersistSessionKey,
    );
  }

  @override
  Future<String?> accessToken() async {
    return await _storage.read(
      key: supabasePersistSessionKey,
    );
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    await _storage.write(
      key: supabasePersistSessionKey,
      value: persistSessionString,
    );
  }

  @override
  Future<void> removePersistedSession() async {
    await _storage.delete(
      key: supabasePersistSessionKey,
    );
  }
}


















// import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// import 'package:supabase_flutter/supabase_flutter.dart';

// /// Stockage de la session Supabase dans le coffre sécurisé du téléphone
// /// (Keystore Android / Keychain iOS) au lieu des préférences en clair.
// ///
// /// Le jeton n'est jamais écrit dans SQLite ni dans les préférences. Les
// /// mots de passe ne sont jamais enregistrés.
// class SecureLocalStorage extends LocalStorage {
//   SecureLocalStorage()
//       : super(
//           initialize: () async {},
//           hasAccessToken: () => _storage.containsKey(key: supabasePersistSessionKey),
//           accessToken: () => _storage.read(key: supabasePersistSessionKey),
//           removePersistedSession: () =>
//               _storage.delete(key: supabasePersistSessionKey),
//           persistSession: (value) =>
//               _storage.write(key: supabasePersistSessionKey, value: value),
//         );

//   static const _storage = FlutterSecureStorage();
// }
