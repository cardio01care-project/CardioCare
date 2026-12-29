import 'dart:convert';

import 'package:flutter/widgets.dart' show StringCharacters;

String? passwordError(String password) {
  if (password.trim().characters.length < 6) {
    return 'Le mot de passe doit contenir au moins 6 caractères.';
  }
  if (utf8.encode(password).length > 72 || password.contains('\u0000')) {
    return '72 octets maximum, sans caractère nul.';
  }
  return null;
}
