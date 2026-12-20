import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/data/sync_service.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

import 'fakes.dart';

void main() {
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

  test('un traceur supprimé ailleurs disparaît, la zone locale reste', () async {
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
