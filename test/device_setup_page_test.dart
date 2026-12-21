import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/features/add/device_setup_page.dart';

import 'fakes.dart';

void main() {
  testWidgets('réglage guidé : SMS prêts, puis le boîtier se connecte', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 5000)
      ..devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    final server = FakeApiServer();
    final id = server.addRemote(
      name: 'Collier Ndaga',
      type: 'animal',
      protocol: 'h02',
    );
    final store = (await tester.runAsync(() async {
      final s = AppStore(
        db: await memoryDatabase(),
        places: const PlaceIndex([]),
        backend: fakeBackend(server, FakeAuth(), gpsServerHost: 'gps.topp.sn'),
      );
      await s.verifyCode('+221770000001', '123456');
      await s.load();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return s;
    }))!;
    final tracker = store.byId(id)!;

    await tester.pumpWidget(
      MaterialApp(home: DeviceSetupPage(store: store, tracker: tracker)),
    );
    await tester.pump();
    expect(find.text('En attente du boîtier'), findsOneWidget);
    // Collier : l'économie de batterie est proposée d'office.
    expect(
      find.text('Toutes les 5 minutes : la batterie tient des semaines'),
      findsOneWidget,
    );
    expect(find.text('Indiquez le numéro de la puce pour envoyer.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Numéro de la puce'),
      '771234567',
    );
    await tester.pump();
    expect(find.text('Indiquez le numéro de la puce pour envoyer.'), findsNothing);
    for (final text in [
      '7100000',
      '8030000\u2423internet',
      '8040000\u2423gps.topp.sn\u24235013',
      '8050000\u2423300',
      '8960000E00',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Le mot de passe d'usine est remplacé en dernier, par un code aléatoire.
    expect(find.text('Nouveau mot de passe'), findsWidgets);
    expect(find.textContaining(RegExp(r'^777\d{4}0000$')), findsOneWidget);

    // Le serveur voit le boîtier : l'écran le dit.
    server.trackers[id]!['deviceSeenAt'] = DateTime.now()
        .toUtc()
        .toIso8601String();
    await tester.runAsync(() async {
      await store.refreshNow();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Boîtier connecté'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    store.dispose();
  });
}
