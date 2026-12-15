import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/sync_service.dart';
import 'package:topp/data/traccar_client.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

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

Fix _fix(int minute) => Fix(
  lat: 14.7 + minute / 1000,
  lng: -17,
  time: DateTime.utc(2026, 12, 15, 10, minute),
  speedKmh: 40,
);

/// Faux serveur Traccar : refuse les appareils non déclarés, comme le vrai.
class _FakeServer {
  final devices = <String>[];
  final received = <Map<String, String>>[];
  int failAfter = 1 << 30;

  late final client = MockClient((request) async {
    if (request.url.path == '/api/devices' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      devices.add(body['uniqueId'] as String);
      return http.Response('{}', 200);
    }
    if (request.url.path == '/api/devices') {
      return http.Response(
        jsonEncode([
          for (final (i, id) in devices.indexed) {'id': i, 'uniqueId': id},
        ]),
        200,
      );
    }
    if (request.url.path == '/api/positions') {
      final box = devices.indexOf(_box.identifier);
      return http.Response(
        jsonEncode([
          if (box >= 0)
            {
              'deviceId': box,
              'fixTime': '2026-12-15T10:00:00.000+00:00',
              'latitude': 14.15,
              'longitude': -16.07,
              'speed': 10,
              'course': 90,
              'attributes': {'batteryLevel': 80},
            },
        ]),
        200,
      );
    }
    if (received.length >= failAfter) throw http.ClientException('coupure');
    if (!devices.contains(request.bodyFields['id'])) {
      return http.Response('', 400);
    }
    received.add(request.bodyFields);
    return http.Response('', 200);
  });

  TraccarClient connect() => TraccarClient(
    ServerConfig(
      apiUrl: Uri.parse('https://gps.example'),
      ingestUrl: Uri.parse('https://ingest.example/'),
      token: 'jeton-test',
    ),
    client: client,
  );
}

void main() {
  sqfliteFfiInit();
  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await db.insertTracker(_phone);
    await db.insertTracker(_box);
  });
  tearDown(() => db.close());

  test('une position reçue deux fois n’est gardée qu’une fois', () async {
    expect(await db.insertFix(_phone.id, _fix(1)), isTrue);
    expect(await db.insertFix(_phone.id, _fix(1)), isFalse);
    expect(await db.pendingCount(), 1);
    expect((await db.lastFix(_phone.id))!.time, _fix(1).time);
  });

  test('retirer un traceur efface ses positions', () async {
    await db.insertFix(_phone.id, _fix(1));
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

  test('après une coupure, rien n’est perdu ni envoyé deux fois', () async {
    for (var i = 0; i < 5; i++) {
      await db.insertFix(_phone.id, _fix(i));
    }
    final server = _FakeServer()..failAfter = 2;
    final states = <SyncState>[];
    final fixes = <Fix>[];
    final sync = SyncService(
      db: db,
      onState: states.add,
      onFix: (_, fix) async => fixes.add(fix),
    );
    addTearDown(sync.dispose);

    sync.configure(server.connect());
    while (states.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(states.last, SyncState.offline);
    expect(await db.pendingCount(), 3);

    server.failAfter = 1 << 30;
    await sync.syncNow();
    expect(states.last, SyncState.upToDate);
    expect(await db.pendingCount(), 0);
    expect(server.received, hasLength(5));
    expect(
      server.received.map((r) => r['timestamp']).toSet(),
      hasLength(5),
    );
    expect(fixes.single.speedKmh, closeTo(18.52, 0.01));
    expect(fixes.single.battery, 80);
  });

  test('l’attente entre deux essais double, sans dépasser 10 minutes', () {
    expect(SyncService.delayAfter(0), const Duration(seconds: 30));
    expect(SyncService.delayAfter(2), const Duration(minutes: 2));
    expect(SyncService.delayAfter(50), const Duration(minutes: 10));
  });

  test('HTTPS est exigé hors serveur de test', () {
    expect(ServerConfig.parseUrl('http://gps.exemple.sn'), isNull);
    expect(ServerConfig.parseUrl('pas une adresse'), isNull);
    expect(ServerConfig.parseUrl('https://gps.exemple.sn'), isNotNull);
    expect(ServerConfig.parseUrl('http://10.0.2.2:8082'), isNotNull);
  });
}
