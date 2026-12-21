import 'protocol.dart';
import 'zone.dart';

/// Ce que l'on suit. Les textes wolof doivent être relus par un locuteur natif.
enum TrackerType {
  moto('Moto', 'Moto bi'),
  car('Voiture', 'Oto bi'),
  truck('Camion', 'Kamioŋ bi'),
  cattle('Troupeau', 'Nag yi', plural: true),
  animal('Animal', 'Mala mi'),
  boat('Pirogue', 'Gaal gi'),
  parcel('Colis', 'Kolis bi'),
  tractor('Tracteur', 'Traktër bi'),
  person('Personne', 'Nit ki');

  const TrackerType(this.label, this.wolof, {this.plural = false});

  final String label;
  final String wolof;
  final bool plural;
}

/// Zone circulaire dont la sortie déclenche une alerte.
class GeoFence {
  const GeoFence({
    required this.lat,
    required this.lng,
    required this.radiusKm,
  });

  final double lat;
  final double lng;
  final double radiusKm;
}

class Tracker {
  const Tracker({
    required this.id,
    required this.name,
    required this.type,
    required this.protocol,
    required this.identifier,
    this.isThisPhone = false,
    this.isOwner = true,
    this.fence,
    this.returnBy,
    this.zones = const [],
    this.nightWatch,
    this.theftWatch,
    this.herdId,
    this.stolen = false,
    this.stillMinutes,
  });

  final String id;
  final String name;
  final TrackerType type;
  final LinkProtocol protocol;

  /// IMEI, numéro de série ou code : c'est l'identifiant envoyé au serveur.
  final String identifier;

  /// Vrai si ce téléphone enregistre lui-même la position.
  final bool isThisPhone;

  /// Faux pour un traceur partagé avec moi en lecture seule.
  final bool isOwner;
  final GeoFence? fence;

  /// Heure de retour prévue (pirogue en mer…), en UTC. Passé ce délai hors
  /// de sa zone, le serveur lève une alerte.
  final DateTime? returnBy;

  /// Zones surveillées par le serveur (compte uniquement).
  final List<Zone> zones;

  /// Surveillance des déplacements de nuit (compte uniquement).
  final NightWatch? nightWatch;

  /// Protection contre le vol (compte uniquement).
  final TheftWatch? theftWatch;

  /// Troupeau dont ce collier est une sentinelle.
  final String? herdId;

  /// Un vol est déclaré et l'animal n'est pas encore retrouvé.
  final bool stolen;

  /// Alerte si immobile en journée pendant ce nombre de minutes.
  final int? stillMinutes;

  Tracker withFence(GeoFence? value) => copyWith(fence: () => value);

  /// [fence] et [returnBy] sont des fonctions pour pouvoir les remettre à
  /// `null`.
  Tracker copyWith({
    String? id,
    bool? isThisPhone,
    GeoFence? Function()? fence,
    DateTime? Function()? returnBy,
    List<Zone>? zones,
    NightWatch? Function()? nightWatch,
    TheftWatch? Function()? theftWatch,
    String? Function()? herdId,
    bool? stolen,
    int? Function()? stillMinutes,
  }) => Tracker(
    id: id ?? this.id,
    name: name,
    type: type,
    protocol: protocol,
    identifier: identifier,
    isThisPhone: isThisPhone ?? this.isThisPhone,
    isOwner: isOwner,
    fence: fence == null ? this.fence : fence(),
    returnBy: returnBy == null ? this.returnBy : returnBy(),
    zones: zones ?? this.zones,
    nightWatch: nightWatch == null ? this.nightWatch : nightWatch(),
    theftWatch: theftWatch == null ? this.theftWatch : theftWatch(),
    herdId: herdId == null ? this.herdId : herdId(),
    stolen: stolen ?? this.stolen,
    stillMinutes: stillMinutes == null ? this.stillMinutes : stillMinutes(),
  );
}

/// Position horodatée. [time] est toujours en UTC.
class Fix {
  Fix({
    required this.lat,
    required this.lng,
    required DateTime time,
    this.speedKmh = 0,
    this.heading = 0,
    this.accuracyM,
    this.battery,
  }) : time = time.toUtc();

  final double lat;
  final double lng;
  final DateTime time;
  final double speedKmh;
  final double heading;
  final double? accuracyM;
  final int? battery;

  static bool isValid(double lat, double lng) =>
      lat.isFinite &&
      lng.isFinite &&
      lat.abs() <= 90 &&
      lng.abs() <= 180 &&
      !(lat == 0 && lng == 0);
}

enum AlertKind {
  leftZone,
  enteredZone,
  sos,
  notReturned,
  nightMovement,
  speeding,
  silent,
  lowBattery,
  isolated,
  immobile,
  arrived,
}

/// Gravité, pour ne pas tout mettre au même niveau.
enum AlertSeverity {
  critical('Urgent'),
  warning('À vérifier'),
  info('Information');

  const AlertSeverity(this.label);

  final String label;
}

extension AlertKindSeverity on AlertKind {
  AlertSeverity get severity => switch (this) {
    AlertKind.sos ||
    AlertKind.nightMovement ||
    AlertKind.speeding => AlertSeverity.critical,
    AlertKind.leftZone ||
    AlertKind.enteredZone ||
    AlertKind.notReturned ||
    AlertKind.silent ||
    AlertKind.isolated ||
    AlertKind.immobile => AlertSeverity.warning,
    AlertKind.lowBattery || AlertKind.arrived => AlertSeverity.info,
  };
}

class TrackerAlert {
  const TrackerAlert({
    required this.trackerId,
    required this.kind,
    required this.time,
    required this.place,
    this.serverId,
    this.zoneName,
    this.detail,
  });

  /// Précision lisible : « 62 km/h », « 19 % », « 950 m ».
  final String? detail;

  /// Zone concernée, quand elle a un nom (« Champ de Modou »).
  final String? zoneName;

  /// Numéro de l'alerte sur le serveur ; nul pour une alerte levée hors
  /// compte, sur ce téléphone.
  final int? serverId;
  final String trackerId;
  final AlertKind kind;
  final DateTime time;
  final String place;
}
