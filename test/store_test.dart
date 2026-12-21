import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/api_client.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/data/sync_service.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/health.dart';
import 'package:topp/domain/herd.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/theft.dart';
import 'package:topp/domain/tracker.dart';
import 'package:topp/domain/zone.dart';

import 'fakes.dart';

void main() {
  // La voix passe par un canal de la plateforme : sans moteur, elle échoue
  // proprement, comme sur un téléphone sans voix installée.
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late FakeApiServer server;
  late FakeAuth auth;
  late AppStore store;

  Future<void> settle() => pumpEventQueue(times: 50);

  setUp(() async {
    db = await memoryDatabase();
    server = FakeApiServer();
    auth = FakeAuth();
    store = AppStore(
      db: db,
      places: const PlaceIndex([Place('Thiès', 14.791, -16.926)]),
      backend: fakeBackend(server, auth),
    );
  });
  tearDown(() async {
    store.dispose();
    await db.close();
  });

  test('il faut se connecter, puis les traceurs du compte arrivent', () async {
    server.addRemote(
      name: 'Camion partagé',
      role: 'viewer',
      lastPosition: {
        'recordedAt': DateTime.now().toUtc().toIso8601String(),
        'lat': 14.791,
        'lng': -16.926,
      },
    );
    await store.load();
    expect(store.needsSignIn, isTrue);
    expect(server.requests, isEmpty, reason: 'rien n’est envoyé avant');

    await store.verifyCode('+221770000001', '123456');
    await settle();
    expect(store.needsSignIn, isFalse);
    expect(store.syncState, SyncState.upToDate);
    final truck = store.trackers.single;
    expect(truck.isOwner, isFalse);
    expect(store.lastFixes[truck.id], isNotNull);
  });

  test('un traceur créé avant la connexion rejoint le compte', () async {
    await db.insertTracker(
      const Tracker(
        id: 'local1',
        name: 'Ma moto',
        type: TrackerType.moto,
        protocol: LinkProtocol.phone,
        identifier: 'topp-local',
        isThisPhone: true,
      ),
    );
    await db.insertFix('local1', fixAt(1));
    auth.signedIn = true;
    await store.load();
    await settle();

    final phone = store.thisPhone!;
    expect(phone.id, isNot('local1'));
    expect(server.trackers.keys, contains(phone.id));
    expect(server.positions[phone.id], hasLength(1));
    expect(store.pending, 0);
  });

  test('un traceur supprimé ailleurs disparaît, la zone reste', () async {
    final keep = server.addRemote(name: 'Gardé');
    final drop = server.addRemote(name: 'Supprimé');
    auth.signedIn = true;
    await store.load();
    await settle();
    await store.setFence(
      store.byId(keep)!,
      const GeoFence(lat: 14, lng: -16, radiusKm: 5),
    );

    server.trackers.remove(drop);
    await store.syncNow();
    await settle();
    expect(store.trackers.map((t) => t.id), [keep]);
    expect(store.byId(keep)!.fence, isNotNull);
    expect(server.trackers[keep]!['geofence'], containsPair('radiusM', 5000));
  });

  test('les alertes du serveur arrivent une fois, sans répéter les anciennes', () async {
    final boat = server.addRemote(name: 'Pirogue', type: 'boat');
    server.addAlert(boat, 'left_zone', at: DateTime.now().subtract(const Duration(days: 1)));
    auth.signedIn = true;
    await store.load();
    await settle();
    expect(store.alerts, hasLength(1));
    expect(store.unseenAlerts, 0, reason: 'déjà là avant la connexion');

    server.addAlert(boat, 'not_returned');
    await store.syncNow();
    await settle();
    await store.syncNow();
    await settle();
    expect(store.alerts.map((a) => a.kind), [
      AlertKind.notReturned,
      AlertKind.leftZone,
    ]);
    expect(store.unseenAlerts, 1);
    expect(store.alerts.first.place, contains('Thiès'));
  });

  test('avec un compte, le SOS part au serveur ; sans réseau il reste ici', () async {
    final moto = server.addRemote(name: 'Moto', type: 'moto');
    auth.signedIn = true;
    await store.load();
    await settle();

    expect(await store.raiseSos(store.byId(moto)!), isTrue);
    await settle();
    expect(server.alerts.single['kind'], 'sos');
    expect(store.alerts.single.serverId, isNotNull);

    server.offline = true;
    expect(await store.raiseSos(store.byId(moto)!), isFalse);
    expect(store.alerts.first.serverId, isNull);
  });

  test('heure de retour et lien de suivi : propriétaire seulement', () async {
    final boat = server.addRemote(name: 'Pirogue', type: 'boat');
    final shared = server.addRemote(name: 'Prêtée', role: 'viewer');
    auth.signedIn = true;
    await store.load();
    await settle();

    final at = DateTime.now().add(const Duration(hours: 5));
    await store.setReturnBy(store.byId(boat)!, at);
    expect(server.trackers[boat]!['returnBy'], at.toUtc().toIso8601String());
    expect(store.byId(boat)!.returnBy, at.toUtc());

    expect(store.canShareLive(store.byId(shared)!), isFalse);
    final link = await store.createShareLink(
      store.byId(boat)!,
      const Duration(hours: 1),
    );
    expect(link.url, startsWith('https://api.test/s/'));
    expect(await store.shareLinks(store.byId(boat)!), hasLength(1));
    await store.revokeShareLink(store.byId(boat)!, link);
    expect(await store.shareLinks(store.byId(boat)!), isEmpty);
  });

  test('dessiner, garder et supprimer une zone ; alerte nommée', () async {
    final herd = server.addRemote(name: 'Troupeau de Samba', type: 'cattle');
    auth.signedIn = true;
    await store.load();
    await settle();
    final tracker = store.byId(herd)!;
    expect(store.canEditZones(tracker), isTrue);

    final zone = await store.saveZone(
      tracker,
      const ZoneDraft(
        name: 'Champ de Modou',
        kind: ZoneKind.forbidden,
        points: [
          (lat: 15.341, lng: -15.389),
          (lat: 15.341, lng: -15.384),
          (lat: 15.346, lng: -15.384),
        ],
      ),
    );
    expect(server.zonesOf(herd).single['kind'], 'forbidden');
    expect(store.byId(herd)!.zones.single.name, 'Champ de Modou');

    // Les zones restent sur le téléphone après redémarrage.
    final again = AppStore(db: db, places: const PlaceIndex([]));
    await again.load();
    expect(again.byId(herd)!.zones.single.isPolygon, isTrue);
    again.dispose();

    server.addAlert(herd, 'arrived', zoneName: 'Parc de nuit');
    server.addAlert(herd, 'entered_zone', zoneName: 'Champ de Modou');
    await store.syncNow();
    await settle();
    expect(store.alerts.first.kind, AlertKind.enteredZone);
    expect(store.alerts.first.zoneName, 'Champ de Modou');
    expect(store.alerts[1].kind, AlertKind.arrived);
    expect(store.alerts[1].kind.severity, AlertSeverity.info);

    await store.deleteZone(store.byId(herd)!, zone);
    expect(server.zonesOf(herd), isEmpty);
    expect(store.byId(herd)!.zones, isEmpty);
  });

  test('surveillance de nuit : réglée, gardée, arrêtée ; alerte lue', () async {
    final cow = server.addRemote(name: 'Vache Ndaga', type: 'animal');
    auth.signedIn = true;
    await store.load();
    await settle();

    await store.setNightWatch(store.byId(cow)!, NightWatch.standard);
    expect(server.trackers[cow]!['nightWatch'], {
      'from': '20:00',
      'until': '06:00',
      'distanceM': 300,
    });

    // Le serveur fait foi à la synchronisation suivante, et ça reste après
    // redémarrage.
    await store.syncNow();
    await settle();
    final again = AppStore(db: db, places: const PlaceIndex([]));
    await again.load();
    expect(again.byId(cow)!.nightWatch?.distanceM, 300);
    again.dispose();

    server.addAlert(cow, 'night_movement');
    await store.syncNow();
    await settle();
    expect(store.alerts.first.kind, AlertKind.nightMovement);

    await store.setNightWatch(store.byId(cow)!, null);
    expect(server.trackers[cow]!['nightWatch'], isNull);
    expect(store.byId(cow)!.nightWatch, isNull);
  });

  test('protection contre le vol : conseillée, gardée ; alertes graduées', () async {
    final bull = server.addRemote(name: 'Taureau Mbaye', type: 'animal');
    auth.signedIn = true;
    await store.load();
    await settle();

    final suggested = TheftWatch.suggestedFor(TrackerType.animal);
    expect(suggested.speedLimitKmh, 12);
    await store.setTheftWatch(store.byId(bull)!, suggested);
    expect(server.trackers[bull]!['theftWatch'], {
      'speedLimitKmh': 12,
      'silenceMinutes': 240,
      'batteryMinPct': 20,
    });
    await store.syncNow();
    await settle();
    expect(store.byId(bull)!.theftWatch, suggested);

    server
      ..addAlert(bull, 'low_battery', extra: {'battery': 19})
      ..addAlert(bull, 'speeding', extra: {'speedKmh': 62.4});
    await store.syncNow();
    await settle();
    final speeding = store.alerts.first;
    expect(speeding.kind, AlertKind.speeding);
    expect(speeding.kind.severity, AlertSeverity.critical);
    expect(speeding.detail, '62 km/h');
    expect(store.alerts[1].detail, 'batterie 19 %');
    expect(store.alerts[1].kind.severity, AlertSeverity.info);

    await store.setTheftWatch(store.byId(bull)!, const TheftWatch());
    expect(server.trackers[bull]!['theftWatch'], isNull);
    expect(store.byId(bull)!.theftWatch, isNull);
  });

  test('troupeau : créé, colliers rangés, réglages copiés, supprimé', () async {
    final c1 = server.addRemote(name: 'Collier 1', type: 'animal');
    final c2 = server.addRemote(name: 'Collier 2', type: 'animal');
    final borrowed = server.addRemote(name: 'Prêté', role: 'viewer');
    auth.signedIn = true;
    await store.load();
    await settle();
    expect(store.ownCollars.map((t) => t.id), isNot(contains(borrowed)));

    final herd = await store.saveHerd(
      const HerdDraft(
        name: 'Troupeau de Samba',
        species: Species.bovins,
        headCount: 40,
        isolationM: 500,
      ),
    );
    final withCollars = await store.setHerdCollars(herd, [c1, c2]);
    expect(withCollars.headsPerCollar, 20);
    expect(store.collarsOf(withCollars).map((t) => t.id), [c1, c2]);

    // L'inventaire reste lisible hors ligne, après redémarrage.
    await settle();
    final again = AppStore(db: db, places: const PlaceIndex([]));
    await again.load();
    expect(again.herds.single.name, 'Troupeau de Samba');
    expect(again.byId(c1)!.herdId, herd.id);
    again.dispose();

    expect(await store.copyHerdSettings(withCollars, store.byId(c1)!), 1);
    expect(server.copiedFrom, [c1]);

    server.addAlert(c2, 'isolated', extra: {'nearestM': 1830});
    await store.syncNow();
    await settle();
    expect(store.alerts.first.kind, AlertKind.isolated);
    expect(store.alerts.first.detail, 'à 1,8 km des autres');

    await store.deleteHerd(withCollars);
    expect(store.herds, isEmpty);
    expect(store.byId(c1)!.herdId, isNull);
    expect(store.trackers, hasLength(3), reason: 'les colliers restent');
  });

  test('vol : déclaré, dossier, retrouvé ; et alerte d’un voisin', () async {
    final bull = server.addRemote(name: 'Taureau Mbaye', type: 'animal');
    auth.signedIn = true;
    await store.load();
    await settle();

    final report = await store.reportTheft(
      store.byId(bull)!,
      shareCommunity: true,
      note: 'Parc ouvert',
    );
    expect(store.byId(bull)!.stolen, isTrue);
    expect(store.openReportFor(store.byId(bull)!)!.id, report.id);
    expect(server.theftReports.single['shareCommunity'], isNull);
    expect(server.theftReports.single['sharedWithCommunity'], isTrue);
    await expectLater(
      store.reportTheft(store.byId(bull)!, shareCommunity: false),
      throwsA(isA<ApiException>()),
    );

    final url = await store.theftDocumentUrl(store.byId(bull)!, report);
    expect(url, startsWith('https://api.test/d/'));

    // Inscription : la première lecture ne compte pas comme nouvelle.
    await store.setCommunityWatch(
      const CommunityWatch(lat: 15.41234, lng: -15.45678, radiusKm: 20),
    );
    await settle();
    expect(store.communityWatch!.lat, 15.41);
    server.communityAlerts.add({
      'id': 7,
      'label': '40 bovins',
      'heading': 'nord',
      'status': 'stolen',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'lat': 15.45,
      'lng': -15.4,
      'distanceKm': 8.2,
      'isOwn': false,
    });
    final before = store.unseenAlerts;
    await store.syncNow();
    await settle();
    expect(store.communityAlerts.single.french, 'Vol signalé à 8,2 km : 40 bovins, parti vers le nord.');
    expect(store.unseenAlerts, before + 1);

    await store.markFound(store.byId(bull)!, report);
    expect(store.byId(bull)!.stolen, isFalse);
    expect(store.openReportFor(store.byId(bull)!), isNull);

    await store.stopCommunityWatch();
    expect(store.communityWatch, isNull);
    expect(store.communityAlerts, isEmpty);
  });

  test('santé : immobilité, carnet avec rappel, point d’eau signalé à sec', () async {
    final cow = server.addRemote(name: 'Vache Ndaga', type: 'animal');
    auth.signedIn = true;
    await store.load();
    await settle();

    await store.setHealthWatch(store.byId(cow)!, 180);
    expect(server.trackers[cow]!['stillMinutes'], 180);
    await store.syncNow();
    await settle();
    expect(store.byId(cow)!.stillMinutes, 180);

    server.addAlert(cow, 'immobile', extra: {'stillMinutes': 195});
    await store.syncNow();
    await settle();
    expect(store.alerts.first.kind, AlertKind.immobile);
    expect(store.alerts.first.detail, 'immobile depuis 3 h 15');

    final herd = await store.saveHerd(
      const HerdDraft(name: 'Samba', species: Species.bovins, headCount: 40),
    );
    final soon = DateTime.now().add(const Duration(days: 5));
    await store.addCare(
      herd,
      CareDraft(
        kind: CareKind.vaccination,
        label: 'PPCB',
        doneOn: DateTime.now().subtract(const Duration(days: 360)),
        nextDue: soon,
      ),
    );
    expect(store.herdById(herd.id)!.nextCareLabel, 'PPCB');
    expect(store.herdsNeedingCare.single.id, herd.id);
    expect((await store.herdCare(herd)).single.kind, CareKind.vaccination);

    await store.addWaterPoint(
      kind: WaterKind.forage,
      name: 'Forage de Dahra',
      lat: 15.35,
      lng: -15.47,
      shared: true,
    );
    final points = await store.waterPoints(15.35, -15.47);
    await store.setWaterStatus(points.single, WaterStatus.dry);
    expect((await store.waterPoints(15.35, -15.47)).single.status, WaterStatus.dry);
  });

  test('un lecteur voit les zones sans pouvoir les changer', () async {
    final herd = server.addRemote(name: 'Troupeau prêté', role: 'viewer');
    server.zonesOf(herd).add({
      'id': 'zone-1',
      'name': 'Pâturage',
      'kind': 'allowed',
      'points': [
        {'lat': 15.34, 'lng': -15.4},
        {'lat': 15.34, 'lng': -15.39},
        {'lat': 15.35, 'lng': -15.39},
      ],
      'isViolated': true,
    });
    auth.signedIn = true;
    await store.load();
    await settle();
    final tracker = store.byId(herd)!;
    expect(store.hasZones(tracker), isTrue);
    expect(store.canEditZones(tracker), isFalse);
    expect(tracker.zones.single.isViolated, isTrue);
  });

  test('le domaine choisi avant connexion part sur le compte', () async {
    await store.load();
    expect(store.domain, isNull);
    await store.setDomain(AppDomain.elevage);
    expect(server.domain, isNull, reason: 'pas encore connecté');

    await store.verifyCode('+221770000001', '123456');
    await settle();
    expect(server.domain, 'elevage');
    expect(store.activeDomain.listTitle, 'Mes troupeaux');
  });

  test('un nouveau téléphone reprend le domaine du compte', () async {
    server.domain = 'peche';
    auth.signedIn = true;
    await store.load();
    await settle();
    expect(store.domain, AppDomain.peche);
    expect(store.activeDomain.defaultType, TrackerType.boat);

    // Le domaine reste après redémarrage, même sans réseau.
    server.offline = true;
    final again = AppStore(db: db, places: const PlaceIndex([]));
    await again.load();
    expect(again.domain, AppDomain.peche);
    again.dispose();
  });

  test('un repère personnel sert à décrire les positions', () async {
    await store.load();
    await store.addLandmark('  champ de Modou ', 14.80, -16.93);
    expect(store.places.describe(14.801, -16.93), contains('champ de Modou'));

    final again = AppStore(
      db: db,
      places: const PlaceIndex([Place('Thiès', 14.791, -16.926)]),
    );
    await again.load();
    expect(again.landmarks.single.name, 'champ de Modou');
    await again.removeLandmark(again.landmarks.single);
    expect(again.places.describe(14.801, -16.93), contains('Thiès'));
    again.dispose();
  });

  test('ajouter demande le serveur, et dit quand il manque le réseau', () async {
    auth.signedIn = true;
    await store.load();
    await settle();
    final moto = await store.addTracker(
      name: 'Moto',
      type: TrackerType.moto,
      protocol: LinkProtocol.phone,
    );
    expect(server.trackers.keys, contains(moto.id));
    expect(store.thisPhone!.id, moto.id);

    server.offline = true;
    await expectLater(
      store.addTracker(
        name: 'Camion',
        type: TrackerType.truck,
        protocol: LinkProtocol.gt06,
        identifier: '490154203237518',
      ),
      throwsA(isA<Object>()),
    );
    expect(store.trackers, hasLength(1));
  });

  test('se déconnecter efface les données du compte', () async {
    server.addRemote(name: 'Camion');
    auth.signedIn = true;
    await store.load();
    await settle();
    expect(store.trackers, isNotEmpty);

    await store.signOut();
    await settle();
    expect(store.needsSignIn, isTrue);
    expect(store.trackers, isEmpty);
    expect(await db.trackers(), isEmpty);
  });

  test('sans serveur, tout fonctionne en local', () async {
    final local = AppStore(db: db, places: const PlaceIndex([]));
    await local.load();
    expect(local.needsSignIn, isFalse);
    final moto = await local.addTracker(
      name: 'Moto',
      type: TrackerType.moto,
      protocol: LinkProtocol.phone,
    );
    expect(moto.identifier, startsWith('topp-'));
    expect(local.syncState, SyncState.localOnly);
    local.dispose();
  });
}
