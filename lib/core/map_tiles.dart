import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Fond de carte clair et désaturé : les repères et les zones dominent
/// (guide de marque, « Carte »). Saturation ramenée à 35 %.
Widget toppTileBuilder(BuildContext context, Widget tileWidget, TileImage _) {
  const s = 0.35;
  const r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
  return ColorFiltered(
    colorFilter: const ColorFilter.matrix([
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0, //
      r, g, b + s, 0, 0, //
      0, 0, 0, 1, 0,
    ]),
    child: tileWidget,
  );
}
