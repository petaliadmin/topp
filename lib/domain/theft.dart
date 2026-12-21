/// Déclaration de vol d'un traceur.
class TheftReport {
  const TheftReport({
    required this.id,
    required this.trackerId,
    required this.stolen,
    required this.since,
    required this.reportedAt,
    this.foundAt,
    this.note,
    this.sharedWithCommunity = false,
  });

  final String id;
  final String trackerId;

  /// Vrai tant que l'animal n'est pas retrouvé.
  final bool stolen;

  /// Dernier moment où il était sûrement en sécurité.
  final DateTime since;
  final DateTime reportedAt;
  final DateTime? foundAt;
  final String? note;
  final bool sharedWithCommunity;

  static TheftReport? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'trackerId': final String trackerId,
      'status': final String status,
      'since': final String since,
      'reportedAt': final String reportedAt,
    }) {
      final map = json as Map<String, dynamic>;
      final sinceAt = DateTime.tryParse(since);
      final reported = DateTime.tryParse(reportedAt);
      if (sinceAt == null || reported == null) return null;
      return TheftReport(
        id: id,
        trackerId: trackerId,
        stolen: status == 'stolen',
        since: sinceAt.toUtc(),
        reportedAt: reported.toUtc(),
        foundAt: switch (map['foundAt']) {
          final String value => DateTime.tryParse(value)?.toUtc(),
          _ => null,
        },
        note: map['note'] as String?,
        sharedWithCommunity: map['sharedWithCommunity'] == true,
      );
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'trackerId': trackerId,
    'status': stolen ? 'stolen' : 'found',
    'since': since.toIso8601String(),
    'reportedAt': reportedAt.toIso8601String(),
    'foundAt': foundAt?.toIso8601String(),
    'note': note,
    'sharedWithCommunity': sharedWithCommunity,
  };
}

/// Vol signalé près de chez soi par un autre éleveur : ni nom ni numéro,
/// une zone d'environ 1 km.
class CommunityAlert {
  const CommunityAlert({
    required this.id,
    required this.label,
    required this.stolen,
    required this.createdAt,
    required this.lat,
    required this.lng,
    required this.distanceKm,
    this.heading,
    this.isOwn = false,
  });

  final int id;

  /// « 40 bovins », « animal ».
  final String label;
  final String? heading;
  final bool stolen;
  final DateTime createdAt;
  final double lat;
  final double lng;
  final double distanceKm;
  final bool isOwn;

  static CommunityAlert? fromJson(Object? json) {
    if (json case {
      'id': final num id,
      'label': final String label,
      'status': final String status,
      'createdAt': final String createdAt,
      'lat': final num lat,
      'lng': final num lng,
      'distanceKm': final num distance,
    }) {
      final created = DateTime.tryParse(createdAt);
      if (created == null) return null;
      final map = json as Map<String, dynamic>;
      return CommunityAlert(
        id: id.toInt(),
        label: label,
        heading: map['heading'] as String?,
        stolen: status == 'stolen',
        createdAt: created.toUtc(),
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        distanceKm: distance.toDouble(),
        isOwn: map['isOwn'] == true,
      );
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'heading': heading,
    'status': stolen ? 'stolen' : 'found',
    'createdAt': createdAt.toIso8601String(),
    'lat': lat,
    'lng': lng,
    'distanceKm': distanceKm,
    'isOwn': isOwn,
  };

  /// « Vol signalé à 8 km : animal, parti vers le nord. »
  String get french {
    final km = distanceKm < 1
        ? 'tout près'
        : 'à ${distanceKm.toStringAsFixed(distanceKm < 10 ? 1 : 0).replaceAll('.', ',')} km';
    if (!stolen) return 'Retrouvé $km : $label.';
    return 'Vol signalé $km : $label'
        '${heading == null ? '' : ', parti vers le $heading'}.';
  }
}

/// Inscription à l'alerte entre éleveurs.
class CommunityWatch {
  const CommunityWatch({
    required this.lat,
    required this.lng,
    required this.radiusKm,
  });

  final double lat;
  final double lng;
  final int radiusKm;

  static CommunityWatch? fromJson(Object? json) => switch (json) {
    {
      'lat': final num lat,
      'lng': final num lng,
      'radiusKm': final num radius,
    } =>
      CommunityWatch(
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        radiusKm: radius.toInt(),
      ),
    _ => null,
  };

  Map<String, Object> toJson() => {
    'lat': lat,
    'lng': lng,
    'radiusKm': radiusKm,
  };
}
