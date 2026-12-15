import 'package:flutter_test/flutter_test.dart';
import 'package:topp/core/format.dart';
import 'package:topp/domain/geo.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/tontine.dart';
import 'package:topp/domain/tracker.dart';

void main() {
  const places = PlaceIndex([
    Place('Dakar', 14.693, -17.447),
    Place('Thiès', 14.791, -16.926),
    Place('le lac Rose', 14.838, -17.234),
  ]);
  final now = DateTime.utc(2026, 12, 15, 12);

  test('distance et cap de Dakar à Thiès', () {
    expect(distanceKm(14.693, -17.447, 14.791, -16.926), closeTo(57, 1));
    expect(bearingDeg(14.693, -17.447, 14.791, -16.926), closeTo(79, 2));
  });

  test('une position se dit par rapport au repère le plus proche', () {
    expect(places.describe(14.791, -16.926), 'tout près de Thiès');
    expect(places.describe(14.881, -16.926), 'à 10 km au nord de Thiès');
    expect(places.describe(14.838, -17.2345), 'tout près du lac Rose');
  });

  test('la recherche ignore les accents', () {
    expect(places.search('thies').single.name, 'Thiès');
    expect(places.search('  '), isEmpty);
  });

  test('la zone probable grandit puis plafonne', () {
    final moving = Fix(lat: 14.7, lng: -17, time: now, speedKmh: 60);
    expect(probableRadiusKm(moving, now), 0);
    expect(
      probableRadiusKm(moving, now.add(const Duration(minutes: 30))),
      closeTo(34.5, 0.01),
    );
    expect(probableRadiusKm(moving, now.add(const Duration(days: 1))), 60);

    final stopped = Fix(lat: 14.7, lng: -17, time: now);
    expect(probableRadiusKm(stopped, now.add(const Duration(hours: 5))), 0);
  });

  test('tontine : le groupe ne manque jamais d’argent', () {
    const tontine = Tontine(
      members: 8,
      dailyContribution: 500,
      trackerPrice: 35000,
    );
    expect(tontine.daysPerTurn, 9);
    expect(tontine.totalDays, 72);
    expect(tontine.totalPerMember, 36000);
    for (var turn = 1; turn <= tontine.members; turn++) {
      expect(
        tontine.dayOfTurn(turn) * 8 * 500,
        greaterThanOrEqualTo(turn * 35000),
      );
    }
  });

  test('formats affichés', () {
    expect(formatCfa(12000), '12 000 F');
    expect(formatCfa(500), '500 F');
    expect(
      formatAge(now.subtract(const Duration(minutes: 5)), now),
      'il y a 5 min',
    );
  });
}
