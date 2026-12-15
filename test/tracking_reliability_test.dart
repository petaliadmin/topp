import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/data/gps_recorder.dart';
import 'package:topp/data/phone_system.dart';
import 'package:topp/data/sync_service.dart';
import 'package:topp/data/traccar_client.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

/// GPS simulé : le test décide des positions et des pannes.
class _FakeRecorder extends GpsRecorder {
  void Function(Fix fix)? _onFix;
  void Function()? _onStopped;
  int starts = 0;
  GpsProblem? nextProblem;

  @override
  bool get isRecording => _onFix != null;

  @override
  Future<GpsProblem?> start({
    required void Function(Fix fix) onFix,
    required void Function() onStopped,
  }) async {
    starts++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (nextProblem case final problem?) return problem;
    _onFix = onFix;
    _onStopped = onStopped;
    return null;
  }

  @override
  Future<void> stop() async => _onFix = _onStopped = null;

  void emit(Fix fix) => _onFix!(fix);

  /// Le service de position s'arrête sans que la personne l'ait voulu.
  void crash() {
    final onStopped = _onStopped;
    _onFix = _onStopped = null;
    onStopped?.call();
  }
}

/// Réglages Android simulés : on note chaque appel.
class _FakeSystem extends PhoneSystem {
  _FakeSystem();

  bool notificationsAllowed = false;
  int notificationRequests = 0;
  final stoppedNotices = <String>[];
  int cancels = 0;
  bool? nativeWanted;

  @override
  Future<PhoneStatus?> status() async => PhoneStatus(
    sdk: 34,
    manufacturer: 'TECNO',
    notificationsAllowed: notificationsAllowed,
    batteryOptimized: true,
  );

  @override
  Future<bool> requestNotifications() async {
    notificationRequests++;
    return notificationsAllowed = true;
  }

  @override
  Future<void> setTrackingWanted(bool wanted) async => nativeWanted = wanted;

  @override
  Future<void> notifyTrackingStopped(String title, String body) async =>
      stoppedNotices.add(body);

  @override
  Future<void> cancelTrackingStopped() async => cancels++;
}

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late _FakeRecorder recorder;
  late _FakeSystem system;

  AppStore newStore() => AppStore(
    db: db,
    places: const PlaceIndex([]),
    recorder: recorder = _FakeRecorder(),
    system: system,
  );

  setUp(() async {
    db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    system = _FakeSystem();
  });
  tearDown(() => db.close());

  Future<AppStore> storeWithPhone() async {
    final store = newStore();
    await store.load();
    await store.addTracker(
      name: 'Mon téléphone',
      type: TrackerType.person,
      protocol: LinkProtocol.phone,
      identifier: 'topp-trajet',
    );
    return store;
  }

  group('reprise du suivi', () {
    test('demande la permission de notifier avant de démarrer', () async {
      final store = await storeWithPhone();
      expect(await store.startRecording(), isNull);
      expect(system.notificationRequests, 1);
      expect(store.isRecording, isTrue);
      expect(system.nativeWanted, isTrue);
      expect(system.cancels, 1);
    });

    test('ne redemande pas une permission déjà donnée', () async {
      system.notificationsAllowed = true;
      final store = await storeWithPhone();
      await store.startRecording();
      expect(system.notificationRequests, 0);
    });

    test('reprend après un redémarrage si le suivi était démarré', () async {
      final before = await storeWithPhone();
      await before.startRecording();

      // Redémarrage : nouvelle mémoire, même base de données.
      final after = newStore();
      await after.load();
      expect(after.isRecording, isFalse);
      expect(after.trackingInterrupted, isTrue);

      expect(await after.resumeTrackingIfWanted(), isTrue);
      expect(after.isRecording, isTrue);
      expect(after.trackingInterrupted, isFalse);
      // La reprise ne réaffiche pas de fenêtre d'autorisation.
      expect(system.notificationRequests, 1);
    });

    test('ne reprend pas un suivi arrêté par la personne', () async {
      final before = await storeWithPhone();
      await before.startRecording();
      await before.stopRecording();
      expect(system.nativeWanted, isFalse);

      final after = newStore();
      await after.load();
      expect(after.trackingInterrupted, isFalse);
      expect(await after.resumeTrackingIfWanted(), isFalse);
      expect(after.isRecording, isFalse);
    });

    test('un arrêt imprévu prévient et propose de reprendre', () async {
      final store = await storeWithPhone();
      await store.startRecording();
      recorder.crash();
      await pumpEventQueue();

      expect(store.trackingInterrupted, isTrue);
      expect(system.stoppedNotices, hasLength(1));
      expect(await store.resumeTrackingIfWanted(), isTrue);
    });

    test('une reprise refusée par le GPS reste signalée', () async {
      final before = await storeWithPhone();
      await before.startRecording();
      final after = newStore();
      await after.load();
      recorder.nextProblem = GpsProblem.serviceOff;

      expect(await after.resumeTrackingIfWanted(), isFalse);
      expect(after.trackingInterrupted, isTrue);
    });

    test('deux retours dans l’appli ne démarrent le GPS qu’une fois', () async {
      final before = await storeWithPhone();
      await before.startRecording();
      final after = newStore();
      await after.load();

      await Future.wait([
        after.resumeTrackingIfWanted(),
        after.resumeTrackingIfWanted(),
      ]);
      expect(recorder.starts, 1);
    });

    test('retirer ce téléphone oublie le suivi voulu', () async {
      final store = await storeWithPhone();
      await store.startRecording();
      await store.removeTracker(store.thisPhone!);
      expect(store.trackingWanted, isFalse);
      expect(system.nativeWanted, isFalse);
    });
  });

  test('un conseil de batterie pour chaque marque courante au Sénégal', () {
    expect(batteryAdvice('TECNO').guide, endsWith('/tecno'));
    expect(batteryAdvice('INFINIX MOBILITY').guide, endsWith('/general'));
    expect(batteryAdvice('itel').guide, endsWith('/general'));
    expect(batteryAdvice('samsung').guide, endsWith('/samsung'));
    expect(batteryAdvice('Redmi').guide, endsWith('/xiaomi'));
    expect(batteryAdvice('').guide, endsWith('/general'));
  });

  test('un trajet de 2 heures avec coupures arrive en entier', () async {
    final store = await storeWithPhone();
    final phone = store.thisPhone!;
    final server = _TripServer();
    final sync = SyncService(db: db, onFix: (_, _) async {}, onState: (_) {});
    addTearDown(sync.dispose);
    sync.configure(server.connect());

    // Une position toutes les 15 s pendant 2 h : 480 positions.
    const total = 480;
    final start = DateTime.utc(2026, 12, 15, 8);
    await store.startRecording();
    for (var i = 0; i < total; i++) {
      final minute = i ~/ 4;
      // Réseau coupé de 30 à 55 min et de 80 à 95 min.
      server.down =
          (minute >= 30 && minute < 55) || (minute >= 80 && minute < 95);
      // À 60 min, le GPS s'arrête ; Topp le relance au retour dans l'appli.
      if (i == 240) {
        recorder.crash();
        await pumpEventQueue();
        expect(store.trackingInterrupted, isTrue);
        expect(await store.resumeTrackingIfWanted(), isTrue);
      }
      // Coupure au milieu d'un envoi, à 100 min.
      if (i == 400) server.cutAfter = server.received.length + 7;
      recorder.emit(
        Fix(
          lat: 14.69 + i / 10000,
          lng: -17.44 + i / 20000,
          time: start.add(Duration(seconds: 15 * i)),
          speedKmh: 30,
        ),
      );
      // L'appli essaie d'envoyer toutes les 10 minutes.
      if (i % 40 == 39) {
        await _settle(store);
        await sync.syncNow();
      }
    }
    await _settle(store);
    server
      ..down = false
      ..cutAfter = null;
    await sync.syncNow();

    expect(server.failures, greaterThan(0), reason: 'des coupures ont eu lieu');
    expect(await db.pendingCount(), 0);
    final times = server.received.map((r) => r['timestamp']).toList();
    expect(times, hasLength(total), reason: 'aucun doublon');
    expect(times.toSet(), hasLength(total), reason: 'aucune perte');

    final trip = await db.history(phone.id, start);
    expect(trip, hasLength(total));
    for (var i = 1; i < trip.length; i++) {
      expect(
        trip[i].time.difference(trip[i - 1].time),
        const Duration(seconds: 15),
        reason: 'trou dans le trajet à la position $i',
      );
    }
  });
}

/// Attend que les positions émises soient écrites dans la base.
Future<void> _settle(AppStore _) async {
  for (var i = 0; i < 50; i++) {
    await pumpEventQueue();
  }
}

/// Faux serveur Traccar dont le réseau peut tomber.
class _TripServer {
  final devices = <String>[];
  final received = <Map<String, String>>[];
  bool down = false;
  int? cutAfter;
  int failures = 0;

  late final client = MockClient((request) async {
    if (down || (cutAfter != null && received.length >= cutAfter!)) {
      failures++;
      throw http.ClientException('réseau coupé');
    }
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
    if (request.url.path == '/api/positions') return http.Response('[]', 200);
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
