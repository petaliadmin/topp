import 'geo.dart';
import 'tracker.dart';

/// Autorisée : alerte à la sortie (pâturage). Interdite : alerte à
/// l'entrée (champ cultivé, route, forêt classée).
enum ZoneKind { allowed, forbidden }

typedef ZonePoint = ({double lat, double lng});

/// Zone surveillée par le serveur : dessinée (polygone) ou ronde.
class Zone {
  const Zone({
    required this.id,
    required this.kind,
    this.name,
    this.points = const [],
    this.center,
    this.radiusM,
    this.isViolated = false,
    this.isPrimary = false,
    this.confirmations = 2,
    this.activeFrom,
    this.activeUntil,
    this.notifyArrival = false,
  });

  final String id;
  final String? name;
  final ZoneKind kind;

  /// Sommets d'une zone dessinée, sans répéter le premier.
  final List<ZonePoint> points;
  final ZonePoint? center;
  final int? radiusM;

  /// Hors d'une zone autorisée, ou dans une zone interdite, d'après le
  /// serveur.
  final bool isViolated;

  /// La zone ronde unique de l'ancien réglage « M'alerter s'il sort ».
  final bool isPrimary;

  /// Positions de suite nécessaires pour changer d'état.
  final int confirmations;

  /// Plage active, heure du Sénégal « HH:MM » (enclos de nuit) ; nulle si
  /// la zone est surveillée tout le temps.
  final String? activeFrom;
  final String? activeUntil;

  bool get isScheduled => activeFrom != null && activeUntil != null;

  /// Zone autorisée : prévenir aussi à l'arrivée (maison, école, quai).
  final bool notifyArrival;

  bool get isPolygon => points.length >= 3;

  bool contains(double lat, double lng) {
    if (isPolygon) return pointInPolygon(lat, lng, points);
    final c = center;
    final r = radiusM;
    if (c == null || r == null) return false;
    return distanceKm(c.lat, c.lng, lat, lng) * 1000 <= r;
  }

  static Zone? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'kind': final String kind,
    }) {
      final map = json as Map<String, dynamic>;
      final zoneKind = ZoneKind.values.asNameMap()[kind];
      if (zoneKind == null) return null;
      final points = <ZonePoint>[
        for (final p in (map['points'] as List<dynamic>?) ?? const [])
          if (p case {'lat': final num lat, 'lng': final num lng})
            (lat: lat.toDouble(), lng: lng.toDouble()),
      ];
      final center = switch (map['center']) {
        {'lat': final num lat, 'lng': final num lng} => (
          lat: lat.toDouble(),
          lng: lng.toDouble(),
        ),
        _ => null,
      };
      final radius = (map['radiusM'] as num?)?.toInt();
      if (points.length < 3 && (center == null || radius == null)) return null;
      return Zone(
        id: id,
        kind: zoneKind,
        name: map['name'] as String?,
        points: points.length >= 3 ? points : const [],
        center: points.length >= 3 ? null : center,
        radiusM: points.length >= 3 ? null : radius,
        isViolated: map['isViolated'] == true,
        isPrimary: map['isPrimary'] == true,
        confirmations: (map['confirmations'] as num?)?.toInt() ?? 2,
        activeFrom: map['activeFrom'] as String?,
        activeUntil: map['activeUntil'] as String?,
        notifyArrival: map['notifyArrival'] == true,
      );
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    if (isPolygon)
      'points': [
        for (final p in points) {'lat': p.lat, 'lng': p.lng},
      ]
    else ...{
      'center': {'lat': center?.lat, 'lng': center?.lng},
      'radiusM': radiusM,
    },
    'isViolated': isViolated,
    'isPrimary': isPrimary,
    'confirmations': confirmations,
    'activeFrom': activeFrom,
    'activeUntil': activeUntil,
    'notifyArrival': notifyArrival,
  };
}

/// Ce que l'utilisateur vient de dessiner, avant l'envoi au serveur.
class ZoneDraft {
  const ZoneDraft({
    required this.name,
    required this.kind,
    required this.points,
    this.activeFrom,
    this.activeUntil,
    this.notifyArrival = false,
  });

  final String name;
  final ZoneKind kind;
  final List<ZonePoint> points;
  final String? activeFrom;
  final String? activeUntil;
  final bool notifyArrival;

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'kind': kind.name,
    'points': [
      for (final p in points) {'lat': p.lat, 'lng': p.lng},
    ],
    if (activeFrom != null && activeUntil != null) ...{
      'activeFrom': activeFrom,
      'activeUntil': activeUntil,
    },
    if (kind == ZoneKind.allowed && notifyArrival) 'notifyArrival': true,
  };
}

/// Protection contre le vol ; un réglage nul est désactivé.
class TheftWatch {
  const TheftWatch({this.speedLimitKmh, this.silenceMinutes, this.batteryMinPct});

  /// Au-delà, l'animal est dans un véhicule.
  final int? speedLimitKmh;

  /// Sans position depuis ce délai : collier arraché, cassé ou vide.
  final int? silenceMinutes;
  final int? batteryMinPct;

  bool get isEmpty =>
      speedLimitKmh == null && silenceMinutes == null && batteryMinPct == null;

  /// Réglages conseillés selon ce qu'on suit.
  static TheftWatch suggestedFor(TrackerType type) => switch (type) {
    TrackerType.cattle || TrackerType.animal => const TheftWatch(
      speedLimitKmh: 12,
      silenceMinutes: 240,
      batteryMinPct: 20,
    ),
    TrackerType.person => const TheftWatch(
      silenceMinutes: 240,
      batteryMinPct: 20,
    ),
    TrackerType.boat => const TheftWatch(
      silenceMinutes: 180,
      batteryMinPct: 20,
    ),
    _ => const TheftWatch(silenceMinutes: 120, batteryMinPct: 20),
  };

  TheftWatch copyWith({
    int? Function()? speedLimitKmh,
    int? Function()? silenceMinutes,
    int? Function()? batteryMinPct,
  }) => TheftWatch(
    speedLimitKmh: speedLimitKmh == null ? this.speedLimitKmh : speedLimitKmh(),
    silenceMinutes: silenceMinutes == null
        ? this.silenceMinutes
        : silenceMinutes(),
    batteryMinPct: batteryMinPct == null ? this.batteryMinPct : batteryMinPct(),
  );

  static TheftWatch? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    int? read(String key) => (json[key] as num?)?.toInt();
    final watch = TheftWatch(
      speedLimitKmh: read('speedLimitKmh'),
      silenceMinutes: read('silenceMinutes'),
      batteryMinPct: read('batteryMinPct'),
    );
    return watch.isEmpty ? null : watch;
  }

  Map<String, Object?> toJson() => {
    'speedLimitKmh': speedLimitKmh,
    'silenceMinutes': silenceMinutes,
    'batteryMinPct': batteryMinPct,
  };

  @override
  bool operator ==(Object other) =>
      other is TheftWatch &&
      other.speedLimitKmh == speedLimitKmh &&
      other.silenceMinutes == silenceMinutes &&
      other.batteryMinPct == batteryMinPct;

  @override
  int get hashCode => Object.hash(speedLimitKmh, silenceMinutes, batteryMinPct);
}

/// Surveillance de nuit : alerte si l'animal s'éloigne de plus de
/// [distanceM] de son point de repos entre [from] et [until].
class NightWatch {
  const NightWatch({
    required this.from,
    required this.until,
    required this.distanceM,
  });

  /// Heures du Sénégal, « HH:MM ».
  final String from;
  final String until;
  final int distanceM;

  static const standard = NightWatch(from: '20:00', until: '06:00', distanceM: 300);

  static NightWatch? fromJson(Object? json) => switch (json) {
    {
      'from': final String from,
      'until': final String until,
      'distanceM': final num distance,
    } =>
      NightWatch(from: from, until: until, distanceM: distance.toInt()),
    _ => null,
  };

  Map<String, Object> toJson() => {
    'from': from,
    'until': until,
    'distanceM': distanceM,
  };
}
