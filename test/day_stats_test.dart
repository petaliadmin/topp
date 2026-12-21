import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/day_stats.dart';
import 'package:topp/domain/tracker.dart';
import 'package:topp/domain/zone.dart';

Fix _at(int minute, double lat, double lng, {double speed = 0}) => Fix(
  lat: lat,
  lng: lng,
  time: DateTime.utc(2026, 12, 21, 8).add(Duration(minutes: minute)),
  speedKmh: speed,
);

void main() {
  test('compte la route, pas l’hésitation du GPS ni les sauts', () {
    final fixes = [
      // À l'arrêt : le GPS bouge de quelques mètres.
      _at(0, 14.7000, -17.4500),
      _at(5, 14.7001, -17.4500),
      // 5,5 km en 10 minutes (environ 33 km/h).
      _at(10, 14.7250, -17.4500),
      _at(15, 14.7500, -17.4500),
      // Saut impossible de 50 km en 1 minute : ignoré.
      _at(16, 15.2000, -17.4500),
      _at(17, 14.7500, -17.4500),
    ];
    final stats = DayStats.from(fixes);
    expect(stats.distanceKm, closeTo(5.56, 0.1));
    expect(stats.movingMinutes, 10);
    expect(stats.maxSpeedKmh, closeTo(33, 1.5));
    expect(stats.firstMove, fixes[1].time);
  });

  test('un trou dans le suivi ne compte ni en route ni dans une parcelle', () {
    const field = Zone(
      id: 'p1',
      name: 'Parcelle nord',
      kind: ZoneKind.allowed,
      points: [
        (lat: 14.69, lng: -17.46),
        (lat: 14.69, lng: -17.44),
        (lat: 14.71, lng: -17.44),
        (lat: 14.71, lng: -17.46),
      ],
    );
    final fixes = [
      _at(0, 14.700, -17.450, speed: 6),
      _at(10, 14.701, -17.450, speed: 6),
      _at(20, 14.702, -17.450, speed: 6),
      // 3 h sans nouvelles, puis hors de la parcelle.
      _at(200, 14.720, -17.450, speed: 6),
      _at(210, 14.721, -17.450, speed: 6),
    ];
    final stats = DayStats.from(fixes, zones: [field]);
    expect(stats.minutesInZone, {'p1': 20});
    expect(stats.movingMinutes, 30);
  });

  test('seules les positions depuis minuit comptent', () {
    final now = DateTime(2026, 12, 21, 15);
    final midnight = DateTime(2026, 12, 21);
    final fixes = [
      Fix(lat: 14.7, lng: -17.4, time: midnight.subtract(const Duration(minutes: 1))),
      Fix(lat: 14.7, lng: -17.4, time: midnight.add(const Duration(minutes: 1))),
    ];
    expect(sinceMidnight(fixes, now), hasLength(1));
  });

  test('l’arrivée ne s’envoie que pour une zone autorisée', () {
    const allowed = ZoneDraft(
      name: 'École',
      kind: ZoneKind.allowed,
      points: [(lat: 1, lng: 1), (lat: 1, lng: 2), (lat: 2, lng: 2)],
      notifyArrival: true,
    );
    expect(allowed.toJson()['notifyArrival'], isTrue);
    const forbidden = ZoneDraft(
      name: 'Route',
      kind: ZoneKind.forbidden,
      points: [(lat: 1, lng: 1), (lat: 1, lng: 2), (lat: 2, lng: 2)],
      notifyArrival: true,
    );
    expect(forbidden.toJson().containsKey('notifyArrival'), isFalse);
  });
}
