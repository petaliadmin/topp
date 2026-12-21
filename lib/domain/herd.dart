/// Espèce d'un troupeau.
enum Species {
  bovins('Bovins'),
  ovins('Moutons'),
  caprins('Chèvres'),
  mixte('Mixte'),
  chevaux('Chevaux'),
  autre('Autre');

  const Species(this.label);

  final String label;
}

/// Troupeau : son effectif réel, suivi par quelques colliers sentinelles.
class Herd {
  const Herd({
    required this.id,
    required this.name,
    required this.species,
    required this.headCount,
    this.isolationM,
    this.isOwner = true,
    this.trackerIds = const [],
  });

  final String id;
  final String name;
  final Species species;

  /// Nombre réel de bêtes, colliers ou non.
  final int headCount;

  /// Alerte si un collier s'éloigne des autres de plus de cette distance.
  final int? isolationM;
  final bool isOwner;
  final List<String> trackerIds;

  int get collarCount => trackerIds.length;

  /// « 1 collier pour 20 têtes » : la couverture du troupeau.
  int? get headsPerCollar =>
      collarCount == 0 ? null : (headCount / collarCount).ceil();

  static Herd? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'headCount': final num headCount,
    }) {
      final map = json as Map<String, dynamic>;
      return Herd(
        id: id,
        name: name,
        species:
            Species.values.asNameMap()[map['species']] ?? Species.autre,
        headCount: headCount.toInt(),
        isolationM: (map['isolationM'] as num?)?.toInt(),
        isOwner: map['isOwner'] != false,
        trackerIds: [
          for (final id in (map['trackerIds'] as List<dynamic>?) ?? const [])
            if (id is String) id,
        ],
      );
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'species': species.name,
    'headCount': headCount,
    'isolationM': isolationM,
    'isOwner': isOwner,
    'trackerIds': trackerIds,
  };
}

/// Ce que l'éleveur saisit pour créer ou modifier un troupeau.
class HerdDraft {
  const HerdDraft({
    required this.name,
    required this.species,
    required this.headCount,
    this.isolationM,
  });

  final String name;
  final Species species;
  final int headCount;
  final int? isolationM;

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'species': species.name,
    'headCount': headCount,
    'isolationM': isolationM,
  };
}
