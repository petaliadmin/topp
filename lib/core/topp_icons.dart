import 'package:flutter/widgets.dart';

/// Icônes propres à Topp (police `ToppIcons`, construite par
/// `tool/brand/build_icon_font.py` à partir des SVG du système de design).
/// Les codes suivent l'ordre du script : ne pas les déplacer.
abstract final class ToppIcons {
  static const _family = 'ToppIcons';

  /// Élevage, troupeau, bovins.
  static const zebu = IconData(0xE000, fontFamily: _family);

  /// Petit bétail : bélier ladoum, mouton, chèvre.
  static const belier = IconData(0xE001, fontFamily: _family);

  /// Pêche, pirogue.
  static const pirogue = IconData(0xE002, fontFamily: _family);

  /// Moto Jakarta, transport.
  static const moto = IconData(0xE003, fontFamily: _family);

  /// Agriculture, champ.
  static const mil = IconData(0xE004, fontFamily: _family);

  /// Point d'eau : puits, forage, mare.
  static const eau = IconData(0xE005, fontFamily: _family);

  /// Domaine Famille.
  static const famille = IconData(0xE006, fontFamily: _family);

  /// Zone : pâturage, quai, zone interdite.
  static const zone = IconData(0xE007, fontFamily: _family);

  /// Position, lieu suivi.
  static const repere = IconData(0xE008, fontFamily: _family);
}
