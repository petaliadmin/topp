import '../domain/geo.dart';
import '../domain/protocol.dart';
import '../domain/tracker.dart';
import 'app_store.dart';

/// Les traceurs d'exemple se reconnaissent à ce préfixe.
const demoPrefix = 'demo-';

bool isDemo(Tracker tracker) => tracker.identifier.startsWith(demoPrefix);

/// Remplit l'application avec des traceurs fictifs, un par état possible :
/// en route, à l'arrêt, hors ligne, en attente, sorti de sa zone.
/// Ne fait rien si les exemples sont déjà là.
Future<void> loadDemoData(AppStore store) async {
  if (store.trackers.any(isDemo)) return;
  final now = DateTime.now();

  // Moto en route de Thiès vers Tivaouane.
  final moto = await _add(
    store,
    'Jakarta de Modou',
    TrackerType.moto,
    LinkProtocol.h02,
    'moto',
  );
  await _drive(
    store,
    moto,
    const [(14.791, -16.926), (14.86, -16.88), (14.95, -16.82)],
    from: now.subtract(const Duration(minutes: 40)),
    to: now.subtract(const Duration(seconds: 30)),
    speedKmh: 42,
    battery: 78,
  );

  // Voiture garée au Plateau après un trajet depuis les Almadies.
  final car = await _add(
    store,
    'Clio d’Awa',
    TrackerType.car,
    LinkProtocol.gt06,
    'voiture',
  );
  await _drive(
    store,
    car,
    const [(14.745, -17.513), (14.712, -17.468), (14.668, -17.432)],
    from: now.subtract(const Duration(minutes: 55)),
    to: now.subtract(const Duration(minutes: 20)),
    speedKmh: 31,
  );
  await store.record(
    car.id,
    Fix(
      lat: 14.668,
      lng: -17.432,
      time: now.subtract(const Duration(minutes: 3)),
    ),
    synced: true,
  );

  // Camion sur la N2 vers Touba, batterie faible.
  final truck = await _add(
    store,
    'Camion Touba Express',
    TrackerType.truck,
    LinkProtocol.teltonika,
    'camion',
  );
  await _drive(
    store,
    truck,
    const [(14.765, -17.27), (14.79, -16.93), (14.70, -16.45)],
    from: now.subtract(const Duration(hours: 2)),
    to: now.subtract(const Duration(minutes: 1)),
    speedKmh: 68,
    battery: 14,
  );

  // Pirogue partie de Kayar : plus de signal depuis 45 min en mer.
  final boat = await _add(
    store,
    'Pirogue Yaay Fatou',
    TrackerType.boat,
    LinkProtocol.osmand,
    'pirogue',
  );
  await _drive(
    store,
    boat,
    const [(14.92, -17.12), (14.95, -17.22), (14.99, -17.31)],
    from: now.subtract(const Duration(hours: 2)),
    to: now.subtract(const Duration(minutes: 45)),
    speedKmh: 14,
    battery: 61,
  );

  // Tracteur au repos près de Richard-Toll.
  final tractor = await _add(
    store,
    'Tracteur de la coopérative',
    TrackerType.tractor,
    LinkProtocol.jt808,
    'tracteur',
  );
  await store.record(
    tractor.id,
    Fix(
      lat: 16.462,
      lng: -15.70,
      time: now.subtract(const Duration(minutes: 6)),
      battery: 93,
    ),
    synced: true,
  );

  // Troupeau près de Linguère, avec une zone de 3 km qu'il vient de quitter.
  final herd = await _add(
    store,
    'Troupeau de Samba',
    TrackerType.cattle,
    LinkProtocol.osmand,
    'troupeau',
  );
  const pasture = (15.395, -15.119);
  await _drive(
    store,
    herd,
    const [pasture, (15.40, -15.11), (15.41, -15.10)],
    from: now.subtract(const Duration(hours: 3)),
    to: now.subtract(const Duration(minutes: 25)),
    speedKmh: 3,
    battery: 52,
  );
  await store.setFence(
    store.byId(herd.id)!,
    GeoFence(lat: pasture.$1, lng: pasture.$2, radiusKm: 3),
  );
  await store.record(
    herd.id,
    Fix(
      lat: 15.43,
      lng: -15.085,
      time: now.subtract(const Duration(minutes: 2)),
      speedKmh: 2.5,
      heading: 40,
      battery: 52,
    ),
    synced: true,
  );

  // Colis pas encore allumé : aucune position.
  await _add(
    store,
    'Colis Sandaga',
    TrackerType.parcel,
    LinkProtocol.gps103,
    'colis',
  );

  // Un appel au secours depuis la pirogue.
  await store.raiseSos(store.byId(boat.id)!);
}

/// Retire tous les traceurs d'exemple et leurs trajets.
Future<void> clearDemoData(AppStore store) async {
  for (final tracker in store.trackers.where(isDemo).toList()) {
    await store.removeTracker(tracker);
  }
}

Future<Tracker> _add(
  AppStore store,
  String name,
  TrackerType type,
  LinkProtocol protocol,
  String code,
) => store.addTracker(
  name: name,
  type: type,
  protocol: protocol,
  identifier: '$demoPrefix$code',
);

/// Enregistre un trajet régulier le long de [waypoints], une position par
/// minute environ, de [from] à [to].
Future<void> _drive(
  AppStore store,
  Tracker tracker,
  List<(double, double)> waypoints, {
  required DateTime from,
  required DateTime to,
  required double speedKmh,
  int? battery,
}) async {
  final steps = (to.difference(from).inMinutes).clamp(6, 40);
  final segments = waypoints.length - 1;
  for (var i = 0; i <= steps; i++) {
    final t = i / steps * segments;
    final s = t.floor().clamp(0, segments - 1);
    final f = t - s;
    final (lat1, lng1) = waypoints[s];
    final (lat2, lng2) = waypoints[s + 1];
    await store.record(
      tracker.id,
      Fix(
        lat: lat1 + (lat2 - lat1) * f,
        lng: lng1 + (lng2 - lng1) * f,
        time: from.add(to.difference(from) * (i / steps)),
        // Petites variations pour un compteur crédible.
        speedKmh: speedKmh * (0.85 + 0.3 * ((i * 7) % 10) / 10),
        heading: bearingDeg(lat1, lng1, lat2, lng2),
        battery: battery,
      ),
      synced: true,
    );
  }
}
