import 'package:flutter_test/flutter_test.dart';
import 'package:topp/core/config.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/place.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late FakeApiServer server;
  late FakeAuth auth;
  late FakePushChannel push;
  late AppStore store;

  Future<void> settle() => pumpEventQueue(times: 50);

  setUp(() async {
    db = await memoryDatabase();
    server = FakeApiServer();
    auth = FakeAuth();
    push = FakePushChannel();
    store = AppStore(
      db: db,
      places: const PlaceIndex([]),
      backend: fakeBackend(server, auth, push: push),
    );
  });
  tearDown(() async {
    store.dispose();
    await db.close();
  });

  test('le téléphone s’enregistre après la connexion, pas avant', () async {
    await store.load();
    await settle();
    expect(server.devices, isEmpty);
    await store.verifyCode('+221770000001', '123456');
    await settle();
    expect(server.devices, {'jeton-firebase-du-telephone-1': 'android'});
  });

  test('un nouveau jeton est renvoyé ; la déconnexion désinscrit', () async {
    await store.verifyCode('+221770000001', '123456');
    await store.load();
    await settle();
    push.refresh('jeton-firebase-renouvele-2');
    await settle();
    expect(server.devices.keys, contains('jeton-firebase-renouvele-2'));

    await store.signOut();
    await settle();
    expect(server.devices.keys, isNot(contains('jeton-firebase-renouvele-2')));
  });

  test('notifications refusées : rien n’est envoyé, l’app marche', () async {
    push.granted = false;
    await store.verifyCode('+221770000001', '123456');
    await store.load();
    await settle();
    expect(server.devices, isEmpty);
    expect(store.needsSignIn, isFalse);
  });

  test('une alerte reçue app ouverte relit le serveur', () async {
    await store.verifyCode('+221770000001', '123456');
    await store.load();
    await settle();
    final before = server.requests.length;
    push.message();
    await settle();
    expect(
      server.requests.skip(before).any((r) => r.url.path == '/trackers'),
      isTrue,
    );
  });

  test('Firebase n’est activé que si les quatre réglages sont là', () {
    expect(
      FirebaseConfig.parse(apiKey: 'k', appId: 'a', senderId: 's', projectId: ''),
      isNull,
    );
    expect(
      FirebaseConfig.parse(
        apiKey: ' k ',
        appId: 'a',
        senderId: 's',
        projectId: 'p',
      )?.apiKey,
      'k',
    );
  });
}
