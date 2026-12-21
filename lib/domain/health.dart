/// Ligne du carnet sanitaire d'un troupeau.
enum CareKind {
  vaccination('Vaccin'),
  deworming('Déparasitage'),
  treatment('Traitement'),
  vetVisit('Visite du vétérinaire'),
  other('Autre');

  const CareKind(this.label);

  final String label;

  String get apiName => this == vetVisit ? 'vet_visit' : name;

  static CareKind fromApi(String? value) => switch (value) {
    'vet_visit' => vetVisit,
    _ => values.asNameMap()[value] ?? other,
  };
}

/// Noms proposés à la saisie ; l'éleveur peut écrire autre chose. Le
/// calendrier vaccinal se décide avec le vétérinaire ou l'agent d'élevage.
const careSuggestions = {
  'bovins': ['PPCB', 'Dermatose nodulaire', 'Pasteurellose', 'Charbon symptomatique'],
  'ovins': ['PPR', 'Pasteurellose', 'Clavelée'],
  'caprins': ['PPR', 'Pasteurellose'],
  'chevaux': ['Peste équine', 'Tétanos'],
};

class CareEntry {
  const CareEntry({
    required this.id,
    required this.kind,
    required this.label,
    required this.doneOn,
    this.nextDue,
    this.heads,
    this.note,
  });

  final String id;
  final CareKind kind;
  final String label;
  final DateTime doneOn;
  final DateTime? nextDue;
  final int? heads;
  final String? note;

  static CareEntry? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'label': final String label,
      'doneOn': final String doneOn,
    }) {
      final map = json as Map<String, dynamic>;
      final done = DateTime.tryParse(doneOn);
      if (done == null) return null;
      return CareEntry(
        id: id,
        kind: CareKind.fromApi(map['kind'] as String?),
        label: label,
        doneOn: done,
        nextDue: switch (map['nextDue']) {
          final String value => DateTime.tryParse(value),
          _ => null,
        },
        heads: (map['heads'] as num?)?.toInt(),
        note: map['note'] as String?,
      );
    }
    return null;
  }
}

class CareDraft {
  const CareDraft({
    required this.kind,
    required this.label,
    required this.doneOn,
    this.nextDue,
    this.heads,
  });

  final CareKind kind;
  final String label;
  final DateTime doneOn;
  final DateTime? nextDue;
  final int? heads;

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Map<String, Object?> toJson() => {
    'kind': kind.apiName,
    'label': label.trim(),
    'doneOn': _day(doneOn),
    if (nextDue != null) 'nextDue': _day(nextDue!),
    if (heads != null) 'heads': heads,
  };
}

/// Où en est un rappel : en retard, bientôt (sous 14 jours), plus tard.
enum CareUrgency { overdue, soon, later }

CareUrgency careUrgency(DateTime due, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  if (due.isBefore(day)) return CareUrgency.overdue;
  if (due.difference(day).inDays <= 14) return CareUrgency.soon;
  return CareUrgency.later;
}

/// Point d'eau ou pâturage repéré.
enum WaterKind {
  forage('Forage'),
  puits('Puits'),
  mare('Mare'),
  abreuvoir('Abreuvoir'),
  paturage('Pâturage');

  const WaterKind(this.label);

  final String label;
}

enum WaterStatus {
  ok('En service'),
  dry('À sec'),
  broken('En panne');

  const WaterStatus(this.label);

  final String label;
}

class WaterPoint {
  const WaterPoint({
    required this.id,
    required this.kind,
    required this.name,
    required this.lat,
    required this.lng,
    required this.shared,
    required this.status,
    required this.statusAt,
    required this.distanceKm,
    required this.isOwn,
  });

  final String id;
  final WaterKind kind;
  final String name;
  final double lat;
  final double lng;
  final bool shared;
  final WaterStatus status;
  final DateTime statusAt;
  final double distanceKm;
  final bool isOwn;

  static WaterPoint? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'lat': final num lat,
      'lng': final num lng,
      'statusAt': final String statusAt,
    }) {
      final map = json as Map<String, dynamic>;
      final at = DateTime.tryParse(statusAt);
      if (at == null) return null;
      return WaterPoint(
        id: id,
        kind: WaterKind.values.asNameMap()[map['kind']] ?? WaterKind.forage,
        name: name,
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        shared: map['shared'] == true,
        status: WaterStatus.values.asNameMap()[map['status']] ?? WaterStatus.ok,
        statusAt: at.toUtc(),
        distanceKm: (map['distanceKm'] as num?)?.toDouble() ?? 0,
        isOwn: map['isOwn'] == true,
      );
    }
    return null;
  }
}
