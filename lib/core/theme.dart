import 'package:flutter/material.dart';

import '../data/models.dart';

class C {
  static const red = Color(0xFFE5243B);
  static const purple = Color(0xFF6D3FE0);
  static const teal = Color(0xFF008F87);
  static const blue = Color(0xFF3D5AFE);
  static const ink = Color(0xFF14172B);
  static const muted = Color(0xFF6B7194);
  static const ok = Color(0xFF1FA971);
  static const warn = Color(0xFFF59E0B);
  static const crit = Color(0xFFE5243B);
  static const line = Color(0xFFE6E8F5);
  static const heroA = Color(0xFF0E3B3A);
  static const heroB = Color(0xFF0A2230);
}

/// Couleur d'accent de chaque espace : patient rouge, médecin violet,
/// secrétaire turquoise. Sans rôle (déconnecté), l'accent du patient.
Color accentFor(Role? role) => switch (role) {
      Role.doctor => C.purple,
      Role.secretary => C.teal,
      _ => C.red,
    };

ThemeData buildTheme(Color accent, {Brightness brightness = Brightness.light}) {
  final dark = brightness == Brightness.dark;
  final seededScheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
  final scheme = dark
      ? seededScheme
      : seededScheme.copyWith(primary: accent, surface: Colors.white);
  final foreground = dark ? scheme.onSurface : C.ink;
  final border = dark ? scheme.outlineVariant : C.line;
  final primary = scheme.primary;
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  return base.copyWith(
    scaffoldBackgroundColor: dark ? scheme.surface : const Color(0xFFF4F5FF),
    textTheme: base.textTheme.apply(bodyColor: foreground, displayColor: foreground),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0,
      foregroundColor: foreground, centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: foreground)),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: shape,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: shape,
        side: BorderSide(color: primary), foregroundColor: primary,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: scheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: primary, width: 1.6))),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface, indicatorColor: primary.withOpacity(.12), height: 68,
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
  );
}
