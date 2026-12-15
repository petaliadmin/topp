import 'dart:math';

import 'tracker.dart';

const _earthRadiusKm = 6371.0088;

double _rad(double degrees) => degrees * pi / 180;

double distanceKm(double lat1, double lng1, double lat2, double lng2) {
  final a =
      pow(sin(_rad(lat2 - lat1) / 2), 2) +
      cos(_rad(lat1)) * cos(_rad(lat2)) * pow(sin(_rad(lng2 - lng1) / 2), 2);
  return 2 * _earthRadiusKm * asin(min(1, sqrt(a)));
}

/// Cap en degrés, de 0 (nord) à 360 dans le sens horaire.
double bearingDeg(double lat1, double lng1, double lat2, double lng2) {
  final y = sin(_rad(lng2 - lng1)) * cos(_rad(lat2));
  final x =
      cos(_rad(lat1)) * sin(_rad(lat2)) -
      sin(_rad(lat1)) * cos(_rad(lat2)) * cos(_rad(lng2 - lng1));
  return (atan2(y, x) * 180 / pi + 360) % 360;
}

double trackLengthKm(List<Fix> fixes) {
  var total = 0.0;
  for (var i = 1; i < fixes.length; i++) {
    final a = fixes[i - 1], b = fixes[i];
    total += distanceKm(a.lat, a.lng, b.lat, b.lng);
  }
  return total;
}

bool isOutside(GeoFence fence, Fix fix) =>
    distanceKm(fence.lat, fence.lng, fix.lat, fix.lng) > fence.radiusKm;

/// Distance que l'objet a pu parcourir depuis sa dernière position connue.
/// Nulle s'il était à l'arrêt ; plafonnée, car au-delà elle n'aide plus.
double probableRadiusKm(Fix last, DateTime now, {double maxKm = 60}) {
  if (last.speedKmh < 2) return 0;
  final hours = max(0, now.difference(last.time).inSeconds) / 3600;
  return min(maxKm, last.speedKmh * 1.15 * hours);
}
