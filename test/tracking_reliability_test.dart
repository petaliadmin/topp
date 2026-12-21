import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/data/gps_recorder.dart';
import 'package:topp/data/phone_system.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

import 'fakes.dart';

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
  // La voix passe par un canal de la plateforme, absent ici.
  TestWidgetsFlutterBinding.ensureInitialized();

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
    db = await memoryDatabase();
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
}
