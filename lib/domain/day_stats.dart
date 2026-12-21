import 'geo.dart' as geo;
import 'tracker.dart';
import 'zone.dart';

/// Ce qu'a fait un traceur depuis minuit : distance, temps en mouvement,
/// vitesse maximale, temps passé dans chaque zone.
class DayStats {
  const DayStats({
    required this.distanceKm,
    required this.movingMinutes,
    required this.maxSpeedKmh,
    required this.minutesInZone,
    this.firstMove,
  });

  final double distanceKm;
  final int movingMinutes;
  final double maxSpeedKmh;

  /// Minutes passées dans chaque zone, par identifiant de zone.
  final Map<String, int> minutesInZone;
  final DateTime? firstMove;

  /// En dessous, c'est l'animal qui broute ou le GPS qui hésite.
  static const movingKmh = 4.0;

  /// Au-delà, un écart entre deux positions est un trou dans le suivi, pas
  /// du temps passé à rouler ou dans une parcelle.
  static const maxGap = Duration(minutes: 15);

  /// Un saut plus rapide est une erreur du GPS : il ne compte pas.
  static const maxKmh = 200.0;

  static DayStats from(List<Fix> fixes, {List<Zone> zones = const []}) {
    var distance = 0.0;
    var moving = Duration.zero;
    var maxSpeed = 0.0;
    DateTime? firstMove;
    final inZone = <String, Duration>{};
    for (var i = 1; i < fixes.length; i++) {
      final a = fixes[i - 1], b = fixes[i];
      final gap = b.time.difference(a.time);
      if (gap <= Duration.zero) continue;
      final km = geo.distanceKm(a.lat, a.lng, b.lat, b.lng);
      final hours = gap.inMilliseconds / 3600000;
      final implied = km / hours;
      if (implied > maxKmh) continue;
      final speed = [implied, a.speedKmh, b.speedKmh].reduce((x, y) => x > y ? x : y);
      if (speed > maxSpeed && speed <= maxKmh) maxSpeed = speed;
      if (gap > maxGap) continue;
      if (implied >= movingKmh || b.speedKmh >= movingKmh) {
        distance += km;
        moving += gap;
        firstMove ??= a.time;
      }
      for (final zone in zones) {
        if (zone.contains(a.lat, a.lng)) {
          inZone[zone.id] = (inZone[zone.id] ?? Duration.zero) + gap;
        }
      }
    }
    return DayStats(
      distanceKm: distance,
      movingMinutes: moving.inMinutes,
      maxSpeedKmh: maxSpeed,
      minutesInZone: {
        for (final e in inZone.entries)
          if (e.value.inMinutes > 0) e.key: e.value.inMinutes,
      },
      firstMove: firstMove,
    );
  }
}

/// Positions depuis minuit, heure du téléphone.
List<Fix> sinceMidnight(List<Fix> fixes, DateTime now) {
  final midnight = DateTime(now.year, now.month, now.day);
  return [
    for (final f in fixes)
      if (!f.time.toLocal().isBefore(midnight)) f,
  ];
}
