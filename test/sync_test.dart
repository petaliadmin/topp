import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/api_client.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/sync_service.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

import 'fakes.dart';

void main() {
  late AppDatabase db;
  late FakeApiServer server;
  late String phoneId;
  late SyncService sync;
  final states = <SyncState>[];
  final remote = <List<RemoteTracker>>[];
  final gone = <String>[];

  setUp(() async {
    db = await memoryDatabase();
    server = FakeApiServer();
    phoneId = server.addRemote(name: 'Moto', type: 'moto', protocol: 'phone');
    await db.insertTracker(
      Tracker(
        id: phoneId,
        name: 'Moto',
        type: TrackerType.moto,
        protocol: LinkProtocol.phone,
        identifier: 'topp-x',
        isThisPhone: true,
      ),
    );
    states.clear();
    remote.clear();
    gone.clear();
    sync = SyncService(
      db: db,
      api: server.api(),
      onRemote: (list) async => remote.add(list),
      onGone: (id) async => gone.add(id),
      onState: states.add,
    )..start();
    // start() lance déjà une synchronisation : on attend qu'elle finisse.
    await pumpEventQueue();
  });
  tearDown(() async {
    sync.dispose();
    await db.close();
  });

  test('envoie toutes les positions par lots de 500, une seule fois', () async {
    for (var i = 0; i < 620; i++) {
      await db.insertFix(phoneId, fixAt(i));
    }
    await sync.syncNow();
    expect(states.last, SyncState.upToDate);
    expect(await db.pendingCount(), 0);
    expect(server.positions[phoneId], hasLength(620));
    final posts = server.requests.where((r) => r.method == 'POST');
    expect(posts, hasLength(2));
    expect(remote.last.single.tracker.id, phoneId);
  });

  test('après une coupure, rien n’est perdu ni envoyé deux fois', () async {
    for (var i = 0; i < 5; i++) {
      await db.insertFix(phoneId, fixAt(i));
    }
    server.offline = true;
    await sync.syncNow();
    expect(states.last, SyncState.offline);
    expect(await db.pendingCount(), 5);

    server.offline = false;
    await sync.syncNow();
    expect(states.last, SyncState.upToDate);
    expect(await db.pendingCount(), 0);
    expect(server.positions[phoneId], hasLength(5));
  });

  test('un envoi refusé n’empêche pas de lire les autres traceurs', () async {
    await db.insertFix(phoneId, fixAt(1));
    server.positionsStatus = 500;
    server.addRemote(name: 'Camion partagé', role: 'viewer');
    await sync.syncNow();
    expect(remote.last, hasLength(2));
    expect(states.last, SyncState.offline);
    expect(await db.pendingCount(), 1, reason: 'à renvoyer plus tard');
  });

  test('un traceur supprimé ailleurs est signalé', () async {
    await db.insertFix(phoneId, fixAt(1));
    server.positionsStatus = 404;
    await sync.syncNow();
    expect(gone, [phoneId]);
  });

  test('l’attente entre deux essais double, sans dépasser 10 minutes', () {
    expect(SyncService.delayAfter(0), const Duration(seconds: 30));
    expect(SyncService.delayAfter(2), const Duration(minutes: 2));
    expect(SyncService.delayAfter(50), const Duration(minutes: 10));
  });

  test('reconnaît un identifiant du serveur', () {
    expect(isServerId(phoneId), isTrue);
    expect(isServerId('k7x2m9'), isFalse);
  });
}
