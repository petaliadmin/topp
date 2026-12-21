import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/tracker.dart';
import 'package:topp/domain/zone.dart';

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

  test('un vol probable passe avant une batterie faible', () {
    expect(AlertKind.sos.severity, AlertSeverity.critical);
    expect(AlertKind.speeding.severity, AlertSeverity.critical);
    expect(AlertKind.nightMovement.severity, AlertSeverity.critical);
    expect(AlertKind.silent.severity, AlertSeverity.warning);
    expect(AlertKind.lowBattery.severity, AlertSeverity.info);
  });

  test('pas de limite de vitesse conseillée pour un véhicule', () {
    expect(TheftWatch.suggestedFor(TrackerType.moto).speedLimitKmh, isNull);
    expect(TheftWatch.suggestedFor(TrackerType.cattle).speedLimitKmh, 12);
    expect(TheftWatch.fromJson({'speedLimitKmh': null}), isNull);
  });

  test('tout type reste accessible depuis au moins un domaine', () {
    final covered = {for (final d in AppDomain.values) ...d.types};
    expect(
      covered,
      containsAll([TrackerType.cattle, TrackerType.boat, TrackerType.person]),
    );
  });
}
