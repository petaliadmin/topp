import 'package:flutter/material.dart';

import '../domain/tracker.dart';
import 'format.dart';
import 'theme.dart';

/// Au-delà, la position est signalée comme ancienne.
const staleAfter = Duration(minutes: 10);

/// Ce qu'un coup d'œil doit dire d'un traceur, comme un chauffeur sur Yango.
enum TrackerStatus {
  waiting('En attente', Icons.hourglass_empty),
  moving('En route', Icons.navigation),
  stopped('À l’arrêt', Icons.local_parking),
  offline('Hors ligne', Icons.signal_cellular_connected_no_internet_0_bar);

  const TrackerStatus(this.label, this.icon);

  final String label;
  final IconData icon;

  static TrackerStatus of(Fix? fix, DateTime now) => switch (fix) {
    null => waiting,
    final f when now.difference(f.time) > staleAfter => offline,
    final f when f.speedKmh >= 2 => moving,
    _ => stopped,
  };

  Color color(ColorScheme scheme) => switch (this) {
    waiting => scheme.onSurfaceVariant,
    moving => scheme.primary,
    stopped => scheme.online,
    offline => scheme.error,
  };

  /// Texte court : « 42 km/h », « Arrêt », « il y a 40 min ».
  String short(Fix? fix, DateTime now) => switch (this) {
    waiting => label,
    moving => '${fix!.speedKmh.round()} km/h',
    stopped => label,
    offline => formatAge(fix!.time, now),
  };
}
