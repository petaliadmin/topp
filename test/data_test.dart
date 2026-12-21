import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

import 'fakes.dart';

const _phone = Tracker(
  id: 'p1',
  name: 'Mon téléphone',
  type: TrackerType.moto,
  protocol: LinkProtocol.phone,
  identifier: 'topp-abc',
  isThisPhone: true,
);
const _box = Tracker(
  id: 'b1',
  name: 'Camion',
  type: TrackerType.truck,
  protocol: LinkProtocol.gt06,
  identifier: '490154203237518',
);

void main() {
  late AppDatabase db;

  setUp(() async {
    db = await memoryDatabase();
    await db.insertTracker(_phone);
    await db.insertTracker(_box);
  });
  tearDown(() => db.close());

  test('une position reçue deux fois n’est gardée qu’une fois', () async {
    expect(await db.insertFix(_phone.id, fixAt(1)), isTrue);
    expect(await db.insertFix(_phone.id, fixAt(1)), isFalse);
    expect(await db.pendingCount(), 1);
    expect((await db.lastFix(_phone.id))!.time, fixAt(1).time);
  });

  test('retirer un traceur efface ses positions', () async {
    await db.insertFix(_phone.id, fixAt(1));
    await db.deleteTracker(_phone.id);
    expect(await db.pendingCount(), 0);
  });

  test('la zone d’alerte est conservée', () async {
    await db.saveFence(
      _box.id,
      const GeoFence(lat: 14, lng: -16, radiusKm: 12),
    );
    final saved = (await db.trackers()).firstWhere((t) => t.id == _box.id);
    expect(saved.fence!.radiusKm, 12);
  });

  test('le serveur fait foi pour la zone, « ce téléphone » reste', () async {
    await db.saveFence(_phone.id, const GeoFence(lat: 1, lng: 1, radiusKm: 9));
    await db.upsertRemoteTracker(
      Tracker(
        id: 'p1',
        name: 'Renommé',
        type: TrackerType.moto,
        protocol: LinkProtocol.phone,
        identifier: 'topp-abc',
        isOwner: false,
        fence: const GeoFence(lat: 14, lng: -16, radiusKm: 3),
        returnBy: DateTime.utc(2026, 12, 20, 18),
      ),
    );
    final saved = (await db.trackers()).firstWhere((t) => t.id == 'p1');
    expect(saved.name, 'Renommé');
    expect(saved.isThisPhone, isTrue);
    expect(saved.isOwner, isFalse);
    expect(saved.fence!.radiusKm, 3);
    expect(saved.returnBy, DateTime.utc(2026, 12, 20, 18));
  });

  test('une alerte du serveur n’est rangée qu’une fois', () async {
    final alert = TrackerAlert(
      serverId: 7,
      trackerId: _box.id,
      kind: AlertKind.notReturned,
      time: DateTime.utc(2026, 12, 20, 18),
      place: 'au large',
    );
    expect(await db.insertAlert(alert), isTrue);
    expect(await db.insertAlert(alert), isFalse);
    expect(await db.serverAlertIds(), {7});
    expect((await db.alerts()).single.kind, AlertKind.notReturned);
  });

  test('changer l’identifiant d’un traceur garde ses positions', () async {
    await db.insertFix(_box.id, fixAt(1));
    await db.insertFix(_box.id, fixAt(2));
    const serverId = '00000000-0000-4000-8000-000000000001';
    await db.replaceTrackerId(
      _box.id,
      const Tracker(
        id: serverId,
        name: 'Camion',
        type: TrackerType.truck,
        protocol: LinkProtocol.gt06,
        identifier: '490154203237518',
      ),
    );
    final ids = (await db.trackers()).map((t) => t.id);
    expect(ids, isNot(contains(_box.id)));
    expect(await db.history(serverId, DateTime.utc(2000)), hasLength(2));
  });

  test('la déconnexion efface les traceurs et garde les réglages', () async {
    await db.insertFix(_phone.id, fixAt(1));
    await db.saveSetting('language', 'french');
    await db.saveSetting('this_phone', 'p1');
    await db.clearAccountData();
    expect(await db.trackers(), isEmpty);
    expect(await db.pendingCount(), 0);
    expect(await db.settings(), {'language': 'french'});
  });
}
