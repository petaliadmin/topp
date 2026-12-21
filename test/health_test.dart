import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/health.dart';
import 'package:topp/domain/herd.dart';
import 'package:topp/features/herds/care_section.dart';

void main() {
  final now = DateTime(2026, 12, 21, 10);

  test('un rappel est en retard, proche ou lointain', () {
    expect(careUrgency(DateTime(2026, 12, 20), now), CareUrgency.overdue);
    expect(careUrgency(DateTime(2026, 12, 21), now), CareUrgency.soon);
    expect(careUrgency(DateTime(2027, 1, 4), now), CareUrgency.soon);
    expect(careUrgency(DateTime(2027, 1, 5), now), CareUrgency.later);
  });

  test('le rappel se dit en clair', () {
    expect(describeDue(DateTime(2026, 12, 16), now), 'en retard de 5 jours');
    expect(describeDue(DateTime(2026, 12, 21), now), 'aujourd’hui');
    expect(describeDue(DateTime(2026, 12, 22), now), 'demain');
    expect(describeDue(DateTime(2026, 12, 24), now), 'dans 3 jours');
    expect(describeDue(DateTime(2027, 6, 3), now), 'le 3 juin 2027');
  });

  test('un soin s’envoie avec des dates sans heure', () {
    final json = CareDraft(
      kind: CareKind.vetVisit,
      label: ' Visite ',
      doneOn: DateTime(2026, 12, 1, 15, 30),
      nextDue: DateTime(2027, 3, 1),
    ).toJson();
    expect(json, {
      'kind': 'vet_visit',
      'label': 'Visite',
      'doneOn': '2026-12-01',
      'nextDue': '2027-03-01',
    });
    expect(CareKind.fromApi('vet_visit'), CareKind.vetVisit);
  });

  test('le prochain rappel d’un troupeau se relit', () {
    final herd = Herd.fromJson({
      'id': 'h',
      'name': 'Samba',
      'species': 'bovins',
      'headCount': 40,
      'nextCare': {'label': 'PPCB', 'dueOn': '2027-06-01'},
    })!;
    expect(herd.nextCareLabel, 'PPCB');
    expect(herd.nextCareDue, DateTime(2027, 6, 1));
    expect(Herd.fromJson(herd.toJson())!.nextCareDue, DateTime(2027, 6, 1));
  });
}
