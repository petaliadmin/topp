import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/tracker.dart';

void main() {
  test('chaque domaine propose ses propres types, sans doublon', () {
    for (final domain in AppDomain.values) {
      expect(domain.types, isNotEmpty, reason: domain.label);
      expect(domain.types.toSet(), hasLength(domain.types.length));
      expect(domain.types, contains(domain.defaultType));
    }
  });

  test('l’élevage commence par le troupeau et propose l’animal seul', () {
    expect(AppDomain.elevage.defaultType, TrackerType.cattle);
    expect(AppDomain.elevage.types, contains(TrackerType.animal));
  });

  test('un domaine inconnu ou absent ne casse rien', () {
    expect(AppDomain.tryParse('elevage'), AppDomain.elevage);
    expect(AppDomain.tryParse('chasse'), isNull);
    expect(AppDomain.tryParse(null), isNull);
  });

  test('tout type reste accessible depuis au moins un domaine', () {
    final covered = {for (final d in AppDomain.values) ...d.types};
    expect(
      covered,
      containsAll([TrackerType.cattle, TrackerType.boat, TrackerType.person]),
    );
  });
}
