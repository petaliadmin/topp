import 'package:flutter/material.dart';

import '../domain/tracker.dart';
import 'topp_icons.dart';

/// Palette de l'identité « repère tissé » (système de design Topp).
/// Chaque couleur a un rôle : voir le guide de marque avant d'en ajouter.
abstract final class ToppColors {
  // Clair
  static const sable = Color(0xFFF7F1E7);
  static const sableHaut = Color(0xFFFFFCF7);
  static const sableDoux = Color(0xFFEEE4D3);
  static const nuit = Color(0xFF1C1712);
  static const nuitDouce = Color(0xFF5C5348);
  static const indigo = Color(0xFF24307A);
  static const trait = Color(0xFF8A7D6B);
  static const filet = Color(0xFFE3D7C3);
  static const succes = vertPetalia;
  static const attention = Color(0xFF8A5300);
  static const danger = Color(0xFFB3261E);
  static const fondDanger = Color(0xFFFBE4DF);
  static const fondAttention = Color(0xFFFBEFD6);

  // Sombre
  static const sableSombre = Color(0xFF16120E);
  static const sableHautSombre = Color(0xFF201A15);
  static const sableDouxSombre = Color(0xFF2B241D);
  static const nuitSombre = Color(0xFFF5EEE3);
  static const nuitDouceSombre = Color(0xFFB9AD9D);
  static const indigoSombre = Color(0xFFAEB8FF);
  static const traitSombre = Color(0xFF7A6E60);
  static const filetSombre = Color(0xFF3A3128);
  static const succesSombre = vertPetaliaClair;
  static const dangerSombre = Color(0xFFFF8A7A);
  static const fondDangerSombre = Color(0xFF3A1A16);
  static const fondAttentionSombre = Color(0xFF33270F);

  // Fixes, identiques dans les deux thèmes
  /// Indigo du logo et de l'icône d'application ; jamais pour du texte sombre.
  static const indigoMarque = Color(0xFF24307A);

  /// Accent en aplat, toujours avec du texte [nuit] dessus.
  static const soleil = Color(0xFFF2B134);

  /// Terre du Sahel : décor seulement, jamais pour un état.
  static const laterite = Color(0xFFB54A24);

  /// Le vert de Pétalia : graine du logo, signature, ce qui va bien.
  static const vertPetalia = Color(0xFF1D7347);

  /// Le même vert, éclairci pour les fonds sombres et l'indigo.
  static const vertPetaliaClair = Color(0xFF62D29B);
}

/// Rayons de l'identité.
abstract final class ToppRadius {
  static const s = 8.0;
  static const m = 14.0;
  static const l = 22.0;
}

ThemeData toppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final surface = isDark ? ToppColors.sableSombre : ToppColors.sable;
  final raised = isDark ? ToppColors.sableHautSombre : ToppColors.sableHaut;
  final soft = isDark ? ToppColors.sableDouxSombre : ToppColors.sableDoux;
  final ink = isDark ? ToppColors.nuitSombre : ToppColors.nuit;
  final muted = isDark ? ToppColors.nuitDouceSombre : ToppColors.nuitDouce;
  final indigo = isDark ? ToppColors.indigoSombre : ToppColors.indigo;
  final danger = isDark ? ToppColors.dangerSombre : ToppColors.danger;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: ToppColors.indigo,
        brightness: brightness,
      ).copyWith(
        primary: indigo,
        onPrimary: isDark ? ToppColors.sableSombre : Colors.white,
        primaryContainer: soft,
        onPrimaryContainer: ink,
        secondary: ToppColors.soleil,
        onSecondary: ToppColors.nuit,
        // Sélections douces (boutons segmentés, puces) : sable, pas de violet.
        secondaryContainer: soft,
        onSecondaryContainer: ink,
        tertiary: isDark ? ToppColors.succesSombre : ToppColors.succes,
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: muted,
        surfaceContainerLowest: raised,
        surfaceContainerLow: raised,
        surfaceContainer: raised,
        surfaceContainerHigh: soft,
        surfaceContainerHighest: soft,
        outline: isDark ? ToppColors.traitSombre : ToppColors.trait,
        outlineVariant: isDark ? ToppColors.filetSombre : ToppColors.filet,
        error: danger,
        onError: isDark ? ToppColors.sableSombre : Colors.white,
        errorContainer: isDark
            ? ToppColors.fondDangerSombre
            : ToppColors.fondDanger,
        onErrorContainer: danger,
        surfaceTint: Colors.transparent,
      );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(ToppRadius.m),
  );
  const buttonText = TextStyle(
    fontFamily: 'Onest',
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );

  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Onest',
    scaffoldBackgroundColor: surface,
    canvasColor: surface,
    dividerColor: scheme.outlineVariant,
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Onest',
        fontSize: 24,
        height: 30 / 24,
        letterSpacing: -0.2,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
    ),
    // Bouton principal : aplat « nuit », texte « sable ».
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: surface,
        disabledBackgroundColor: ink.withValues(alpha: 0.16),
        disabledForegroundColor: ink.withValues(alpha: 0.45),
        minimumSize: const Size(64, 52),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        side: BorderSide(color: scheme.outline),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: indigo,
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: soft,
      // Bordure « soulignée » : l'étiquette reste dans le champ coloré.
      border: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(ToppRadius.m),
        borderSide: BorderSide.none,
      ),
      focusedBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(ToppRadius.m),
        borderSide: BorderSide(color: indigo, width: 2),
      ),
      errorBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(ToppRadius.m),
        borderSide: BorderSide(color: danger, width: 2),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: soft,
      selectedColor: indigo,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.s),
      ),
      labelStyle: TextStyle(fontFamily: 'Onest', color: ink, fontSize: 14),
      secondaryLabelStyle: TextStyle(
        fontFamily: 'Onest',
        color: scheme.onPrimary,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      iconTheme: IconThemeData(color: ink, size: 18),
    ),
    cardTheme: CardThemeData(
      color: raised,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.l),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: raised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(ToppRadius.l)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.l),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: ink,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.m),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? surface : muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? indigo : soft,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: raised,
      surfaceTintColor: Colors.transparent,
      indicatorColor: soft,
      height: 68,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? indigo : muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Onest',
          fontSize: 13,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? ink : muted,
        ),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: indigo),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      contentTextStyle: TextStyle(fontFamily: 'Onest', color: surface),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.m),
      ),
    ),
  );
}

extension StatusColors on ColorScheme {
  /// En ligne, positions reçues, dans la zone (jeton `succes`).
  Color get online =>
      brightness == Brightness.dark ? ToppColors.succesSombre : ToppColors.succes;

  /// Alerte moyenne, réglage à corriger (jeton `attention`).
  Color get warning => brightness == Brightness.dark
      ? ToppColors.soleil
      : ToppColors.attention;

  /// Fond des cartes d'alerte moyenne (jeton `fond-attention`).
  Color get warningContainer => brightness == Brightness.dark
      ? ToppColors.fondAttentionSombre
      : ToppColors.fondAttention;
}

extension TrackerTypeIcon on TrackerType {
  /// Icônes Topp pour les sujets du terrain, Material arrondi pour le reste.
  IconData get icon => switch (this) {
    TrackerType.moto => ToppIcons.moto,
    TrackerType.car => Icons.directions_car_rounded,
    TrackerType.truck => Icons.local_shipping_rounded,
    TrackerType.cattle => ToppIcons.zebu,
    TrackerType.animal => ToppIcons.belier,
    TrackerType.boat => ToppIcons.pirogue,
    TrackerType.parcel => Icons.inventory_2_rounded,
    TrackerType.tractor => Icons.agriculture_rounded,
    TrackerType.person => Icons.person_rounded,
  };
}
