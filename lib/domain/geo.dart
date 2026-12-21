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

/// Vrai si le point est dans le polygone (méthode du rayon). Les zones
/// font au plus quelques dizaines de km : la projection plate suffit.
bool pointInPolygon(
  double lat,
  double lng,
  List<({double lat, double lng})> polygon,
) {
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final a = polygon[i], b = polygon[j];
    final crosses = (a.lat > lat) != (b.lat > lat);
    if (crosses &&
        lng < (b.lng - a.lng) * (lat - a.lat) / (b.lat - a.lat) + a.lng) {
      inside = !inside;
    }
  }
  return inside;
}

/// Vrai si deux bords non voisins du polygone se croisent (forme en
/// « nœud papillon »), que le serveur refuserait.
bool polygonSelfIntersects(List<({double lat, double lng})> polygon) {
  final n = polygon.length;
  if (n < 4) return false;
  double cross(
    ({double lat, double lng}) o,
    ({double lat, double lng}) a,
    ({double lat, double lng}) b,
  ) => (a.lng - o.lng) * (b.lat - o.lat) - (a.lat - o.lat) * (b.lng - o.lng);
  bool segmentsCross(int i, int j) {
    final p1 = polygon[i], p2 = polygon[(i + 1) % n];
    final q1 = polygon[j], q2 = polygon[(j + 1) % n];
    final d1 = cross(q1, q2, p1), d2 = cross(q1, q2, p2);
    final d3 = cross(p1, p2, q1), d4 = cross(p1, p2, q2);
    return d1 * d2 < 0 && d3 * d4 < 0;
  }

  for (var i = 0; i < n; i++) {
    for (var j = i + 2; j < n; j++) {
      if (i == 0 && j == n - 1) continue; // Bords voisins par la fermeture.
      if (segmentsCross(i, j)) return true;
    }
  }
  return false;
}

/// Surface approchée en m² (projection équirectangulaire locale).
double polygonAreaM2(List<({double lat, double lng})> polygon) {
  if (polygon.length < 3) return 0;
  final lat0 = _rad(polygon.first.lat);
  const metersPerDegree = 111320.0;
  var sum = 0.0;
  for (var i = 0; i < polygon.length; i++) {
    final a = polygon[i], b = polygon[(i + 1) % polygon.length];
    final ax = a.lng * metersPerDegree * cos(lat0), ay = a.lat * metersPerDegree;
    final bx = b.lng * metersPerDegree * cos(lat0), by = b.lat * metersPerDegree;
    sum += ax * by - bx * ay;
  }
  return sum.abs() / 2;
}
