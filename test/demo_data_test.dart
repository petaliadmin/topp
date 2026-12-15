import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/core/status.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/data/demo_data.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

void main() {
  sqfliteFfiInit();
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppStore> emptyStore() async {
    final store = AppStore(
      db: await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      ),
      places: PlaceIndex.fromJson(
        File('assets/places.json').readAsStringSync(),
      ),
    );
    addTearDown(store.db.close);
    return store;
  }

  test('les exemples couvrent chaque état et chaque alerte', () async {
    final store = await emptyStore();
    await loadDemoData(store);

    expect(store.trackers, hasLength(7));
    final now = DateTime.now();
    final statuses = {
      for (final t in store.trackers)
        TrackerStatus.of(store.lastFixes[t.id], now),
    };
    expect(statuses, containsAll(TrackerStatus.values));
    expect(
      store.alerts.map((a) => a.kind),
      containsAll([AlertKind.leftZone, AlertKind.sos]),
    );
    final moto = store.trackers.firstWhere((t) => t.type == TrackerType.moto);
    expect((await store.todayTrack(moto.id)).length, greaterThan(10));
  });

  test('se charge une seule fois et s’efface sans toucher au reste', () async {
    final store = await emptyStore();
    final own = await store.addTracker(
      name: 'Ma moto',
      type: TrackerType.moto,
      protocol: LinkProtocol.gt06,
      identifier: '490154203237518',
    );
    await loadDemoData(store);
    await loadDemoData(store);
    expect(store.trackers, hasLength(8));

    await clearDemoData(store);
    expect(store.trackers.map((t) => t.id), [own.id]);
    expect(store.alerts, isEmpty);
  });
}
