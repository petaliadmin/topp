import 'package:flutter/material.dart';

import '../domain/tracker.dart';

abstract final class ToppColors {
  static const blue = Color(0xFF1F5EFF);
  static const ink = Color(0xFF17191C);
  static const red = Color(0xFFD3261A);
  static const green = Color(0xFF0B7A43);
}

ThemeData toppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final ink = isDark ? const Color(0xFFF3F4F5) : ToppColors.ink;
  final surface = isDark ? const Color(0xFF17191C) : Colors.white;
  final soft = isDark ? const Color(0xFF24272B) : const Color(0xFFF4F4F2);
  final accent = isDark ? const Color(0xFF7EA2FF) : ToppColors.blue;
  final scheme = ColorScheme.fromSeed(
    seedColor: ToppColors.blue,
    brightness: brightness,
  ).copyWith(
    primary: accent,
    onPrimary: isDark ? ToppColors.ink : Colors.white,
    surface: surface,
    onSurface: ink,
    onSurfaceVariant: isDark
        ? const Color(0xFFA5ABB2)
        : const Color(0xFF62666C),
    surfaceContainerHighest: soft,
    outlineVariant: isDark ? const Color(0xFF33373C) : const Color(0xFFE8E8E5),
    error: isDark ? const Color(0xFFFF8376) : ToppColors.red,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonText = TextStyle(
    fontFamily: 'Onest',
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );

  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Onest',
    scaffoldBackgroundColor: surface,
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Onest',
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: surface,
        minimumSize: const Size(64, 52),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: soft,
      // Bordure « soulignée » : l'étiquette reste dans le champ coloré.
      border: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: ink, width: 1.5),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: soft,
      height: 68,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
    ),
  );
}

extension StatusColors on ColorScheme {
  Color get online => brightness == Brightness.dark
      ? const Color(0xFF5DD693)
      : ToppColors.green;

  /// Réglage à corriger (jeton `attention` de l'identité).
  Color get warning => brightness == Brightness.dark
      ? const Color(0xFFF2B134)
      : const Color(0xFF8A5300);
}

extension TrackerTypeIcon on TrackerType {
  IconData get icon => switch (this) {
    TrackerType.moto => Icons.two_wheeler,
    TrackerType.car => Icons.directions_car,
    TrackerType.truck => Icons.local_shipping,
    TrackerType.cattle => Icons.pets,
    TrackerType.animal => Icons.cruelty_free_outlined,
    TrackerType.boat => Icons.sailing,
    TrackerType.parcel => Icons.inventory_2,
    TrackerType.tractor => Icons.agriculture,
    TrackerType.person => Icons.person,
  };
}
