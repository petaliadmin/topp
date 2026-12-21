import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/geo.dart';
import 'package:topp/domain/zone.dart';

/// Pâturage carré d'environ 1,1 km de côté près de Dahra.
const _pasture = <ZonePoint>[
  (lat: 15.34, lng: -15.4),
  (lat: 15.34, lng: -15.39),
  (lat: 15.35, lng: -15.39),
  (lat: 15.35, lng: -15.4),
];

void main() {
  test('un point est dans le pâturage ou dehors', () {
    expect(pointInPolygon(15.345, -15.395, _pasture), isTrue);
    expect(pointInPolygon(15.345, -15.401, _pasture), isFalse);
    expect(pointInPolygon(15.36, -15.395, _pasture), isFalse);
  });

  test('repère une forme en nœud papillon', () {
    expect(polygonSelfIntersects(_pasture), isFalse);
    final bowtie = [_pasture[0], _pasture[2], _pasture[1], _pasture[3]];
    expect(polygonSelfIntersects(bowtie), isTrue);
    expect(polygonSelfIntersects(_pasture.sublist(0, 3)), isFalse);
  });

  test('la surface est du bon ordre de grandeur', () {
    // Environ 1,07 km x 1,11 km.
    expect(polygonAreaM2(_pasture), closeTo(1.19e6, 0.05e6));
  });

  test('une zone se relit telle qu’envoyée par le serveur', () {
    final zone = Zone.fromJson({
      'id': 'z1',
      'name': 'Champ de Modou',
      'kind': 'forbidden',
      'shape': 'polygon',
      'points': [
        for (final p in _pasture) {'lat': p.lat, 'lng': p.lng},
      ],
      'isViolated': true,
      'isPrimary': false,
      'confirmations': 2,
    })!;
    expect(zone.kind, ZoneKind.forbidden);
    expect(zone.isPolygon, isTrue);
    expect(zone.contains(15.345, -15.395), isTrue);
    final again = Zone.fromJson(zone.toJson())!;
    expect(again.points, zone.points);
    expect(again.isViolated, isTrue);
  });

  test('un enclos de nuit garde ses heures', () {
    final pen = Zone.fromJson({
      'id': 'z5',
      'kind': 'allowed',
      'name': 'Enclos',
      'points': [
        for (final p in _pasture) {'lat': p.lat, 'lng': p.lng},
      ],
      'activeFrom': '20:00',
      'activeUntil': '06:00',
    })!;
    expect(pen.isScheduled, isTrue);
    expect(Zone.fromJson(pen.toJson())!.activeUntil, '06:00');
    const draft = ZoneDraft(
      name: 'Enclos',
      kind: ZoneKind.allowed,
      points: _pasture,
      activeFrom: '20:00',
      activeUntil: '06:00',
    );
    expect(draft.toJson()['activeFrom'], '20:00');
    const allDay = ZoneDraft(name: 'P', kind: ZoneKind.allowed, points: _pasture);
    expect(allDay.toJson().containsKey('activeFrom'), isFalse);
  });

  test('une zone ronde et des données abîmées', () {
    final round = Zone.fromJson({
      'id': 'z2',
      'kind': 'allowed',
      'center': {'lat': 15.345, 'lng': -15.395},
      'radiusM': 300,
    })!;
    expect(round.isPolygon, isFalse);
    expect(round.contains(15.346, -15.395), isTrue);
    expect(round.contains(15.36, -15.395), isFalse);
    expect(Zone.fromJson({'id': 'z3', 'kind': 'allowed'}), isNull);
    expect(Zone.fromJson({'id': 'z4', 'kind': 'inconnue', 'radiusM': 9}), isNull);
    expect(Zone.fromJson('rien'), isNull);
  });
}
