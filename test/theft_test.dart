import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/theft.dart';

void main() {
  test('une alerte de voisin se lit en clair, sans nom ni numéro', () {
    final alert = CommunityAlert.fromJson({
      'id': 3,
      'label': 'animal',
      'heading': null,
      'status': 'stolen',
      'createdAt': '2026-12-21T02:10:00Z',
      'lat': 15.45,
      'lng': -15.4,
      'distanceKm': 12.4,
      'isOwn': false,
    })!;
    expect(alert.french, 'Vol signalé à 12 km : animal.');
    final found = CommunityAlert.fromJson({...alert.toJson(), 'status': 'found'})!;
    expect(found.french, 'Retrouvé à 12 km : animal.');
    expect(CommunityAlert.fromJson({'id': 1}), isNull);
  });

  test('une déclaration se relit telle qu’envoyée', () {
    final report = TheftReport.fromJson({
      'id': 'r1',
      'trackerId': 't1',
      'status': 'found',
      'since': '2026-12-20T22:30:00Z',
      'reportedAt': '2026-12-21T01:30:00Z',
      'foundAt': '2026-12-21T09:00:00Z',
      'note': 'Retrouvé au marché de Dahra',
      'sharedWithCommunity': true,
    })!;
    expect(report.stolen, isFalse);
    expect(TheftReport.fromJson(report.toJson())!.foundAt, report.foundAt);
  });
}
