import 'dart:convert';

import 'geo.dart';

class Place {
  const Place(this.name, this.lat, this.lng);

  final String name;
  final double lat;
  final double lng;

  /// « de Thiès », « du lac Rose ».
  String get withDe =>
      name.startsWith('le ') ? 'du ${name.substring(3)}' : 'de $name';

  String get shortName => name.replaceFirst(RegExp('^(le |la |l’)'), '');
}

class NearbyPlace {
  const NearbyPlace(this.place, this.distanceKm, this.direction);

  final Place place;
  final double distanceKm;
  final String direction;

  /// « à 4,2 km au nord de Thiès », comme on l'explique à l'oral.
  String get description {
    if (distanceKm < 0.6) return 'tout près ${place.withDe}';
    final digits = distanceKm < 10 ? 1 : 0;
    final km = distanceKm
        .toStringAsFixed(digits)
        .replaceFirst('.', ',')
        .replaceFirst(RegExp(r',0$'), '');
    return 'à $km km $direction ${place.withDe}';
  }
}

/// Décrit une position par rapport au repère connu le plus proche.
class PlaceIndex {
  const PlaceIndex(this.places);

  factory PlaceIndex.fromJson(String source) => PlaceIndex([
    for (final item in jsonDecode(source) as List<dynamic>)
      if (item case {
        'name': final String name,
        'lat': final num lat,
        'lng': final num lng,
      })
        Place(name, lat.toDouble(), lng.toDouble()),
  ]);

  final List<Place> places;

  static const _directions = [
    'au nord',
    'au nord-est',
    'à l’est',
    'au sud-est',
    'au sud',
    'au sud-ouest',
    'à l’ouest',
    'au nord-ouest',
  ];

  NearbyPlace? nearest(double lat, double lng) {
    Place? best;
    var bestKm = double.infinity;
    for (final place in places) {
      final km = distanceKm(lat, lng, place.lat, place.lng);
      if (km < bestKm) {
        best = place;
        bestKm = km;
      }
    }
    if (best == null) return null;
    final bearing = bearingDeg(best.lat, best.lng, lat, lng);
    return NearbyPlace(best, bestKm, _directions[(bearing / 45).round() % 8]);
  }

  String describe(double lat, double lng) =>
      nearest(lat, lng)?.description ??
      '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';

  List<Place> search(String query) {
    final needle = _fold(query.trim());
    if (needle.isEmpty) return const [];
    return places.where((p) => _fold(p.name).contains(needle)).take(6).toList();
  }

  /// Ignore les accents : « thies » doit trouver « Thiès ».
  static String _fold(String value) => value
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[îï]'), 'i')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll(RegExp('[ûùü]'), 'u')
      .replaceAll('ñ', 'n');
}
