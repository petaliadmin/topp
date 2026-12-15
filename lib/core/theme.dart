import 'package:flutter/material.dart';

import '../domain/tracker.dart';

/// Palette tirée du drapeau : vert pour « en ligne », jaune pour la marque,
/// rouge pour le danger. Le noir porte les actions principales.
abstract final class ToppColors {
  static const ink = Color(0xFF101216);
  static const blue = Color(0xFF2257FF);
  static const sun = Color(0xFFFFC72C);
  static const red = Color(0xFFD92D20);
  static const green = Color(0xFF0E8A4F);
  static const sand = Color(0xFFF6F4EF);
}

abstract final class ToppRadius {
  static const card = 20.0;
  static const control = 16.0;
  static const sheet = 28.0;
}

/// Ombre douce des éléments posés sur la carte.
List<BoxShadow> floatingShadow(Brightness brightness) => [
  BoxShadow(
    color: Colors.black.withValues(
      alpha: brightness == Brightness.dark ? 0.5 : 0.12,
    ),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

ThemeData toppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final ink = isDark ? const Color(0xFFF2F3F5) : ToppColors.ink;
  final surface = isDark ? const Color(0xFF121418) : Colors.white;
  final soft = isDark ? const Color(0xFF1E2126) : ToppColors.sand;
  final accent = isDark ? const Color(0xFF7FA0FF) : ToppColors.blue;
  final outline = isDark ? const Color(0xFF2C3036) : const Color(0xFFE9E6DF);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: ToppColors.blue,
        brightness: brightness,
      ).copyWith(
        primary: accent,
        onPrimary: isDark ? ToppColors.ink : Colors.white,
        secondary: ToppColors.sun,
        onSecondary: ToppColors.ink,
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: isDark
            ? const Color(0xFFA3A9B1)
            : const Color(0xFF5E636A),
        surfaceContainerHighest: soft,
        outlineVariant: outline,
        error: isDark ? const Color(0xFFFF8A7A) : ToppColors.red,
      );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(ToppRadius.control),
  );
  const buttonText = TextStyle(
    fontFamily: 'Onest',
    fontSize: 16,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
  );

  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Onest',
    scaffoldBackgroundColor: surface,
    splashFactory: InkSparkle.splashFactory,
    textTheme: TextTheme(
      headlineMedium: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: ink,
      ),
      titleLarge: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: ink,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleSpacing: 20,
      toolbarHeight: 68,
      titleTextStyle: TextStyle(
        fontFamily: 'Onest',
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: surface,
        disabledBackgroundColor: soft,
        minimumSize: const Size(64, 56),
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
    chipTheme: ChipThemeData(
      backgroundColor: surface,
      selectedColor: ink,
      side: BorderSide(color: outline),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontFamily: 'Onest',
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: 'Onest',
        fontWeight: FontWeight.w600,
        color: surface,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: ink,
        selectedForegroundColor: surface,
        foregroundColor: ink,
        side: BorderSide(color: outline),
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: ink,
      thumbColor: ink,
      inactiveTrackColor: outline,
      overlayColor: ink.withValues(alpha: 0.08),
      trackHeight: 6,
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.online : null,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : null,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.transparent : null,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: soft,
      // Bordure « soulignée » : l'étiquette reste dans le champ coloré.
      border: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(ToppRadius.control),
        borderSide: BorderSide.none,
      ),
      enabledBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(ToppRadius.control),
        borderSide: BorderSide.none,
      ),
      focusedBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(ToppRadius.control),
        borderSide: BorderSide(color: ink, width: 2),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.sheet),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: soft,
      indicatorShape: const StadiumBorder(),
      height: 72,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'Onest',
          fontSize: 12.5,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? ink
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      contentTextStyle: TextStyle(fontFamily: 'Onest', color: surface),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.control),
      ),
    ),
  );
}

extension StatusColors on ColorScheme {
  Color get online => brightness == Brightness.dark
      ? const Color(0xFF5DD693)
      : ToppColors.green;

  /// Jaune lisible sur fond clair comme sombre.
  Color get warning => brightness == Brightness.dark
      ? const Color(0xFFFFD166)
      : const Color(0xFFB25E00);
}

extension TrackerTypeIcon on TrackerType {
  IconData get icon => switch (this) {
    TrackerType.moto => Icons.two_wheeler,
    TrackerType.car => Icons.directions_car,
    TrackerType.truck => Icons.local_shipping,
    TrackerType.cattle => Icons.pets,
    TrackerType.boat => Icons.sailing,
    TrackerType.parcel => Icons.inventory_2,
    TrackerType.tractor => Icons.agriculture,
    TrackerType.person => Icons.person,
  };
}
