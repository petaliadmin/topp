import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/app.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

import 'fakes.dart';

/// Parcourt chaque écran sur un petit Android (360 x 640) et échoue au moindre
/// débordement. Avec `--update-goldens`, enregistre aussi les images.
void main() {
  sqfliteFfiInit();

  setUpAll(() async {
    // Le cache des cartes demande un dossier à Android, absent des tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => Directory.systemTemp.createTempSync('topp').path,
        );
    final onest = FontLoader('Onest');
    for (final w in ['400Regular', '500Medium', '600SemiBold', '700Bold']) {
      onest.addFont(rootBundle.load('assets/fonts/Onest_$w.ttf'));
    }
    await onest.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final toppIcons = FontLoader('ToppIcons')
      ..addFont(rootBundle.load('assets/fonts/ToppIcons.ttf'));
    await toppIcons.load();
  });

  Future<AppStore> seededStore() async {
    final store = AppStore(
      db: await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      ),
      places: PlaceIndex.fromJson(
        File('assets/places.json').readAsStringSync(),
      ),
    );
    await store.setDomain(AppDomain.transport);
    final now = DateTime.now();
    final moto = await store.addTracker(
      name: 'Jakarta de Modou',
      type: TrackerType.moto,
      protocol: LinkProtocol.h02,
      identifier: '9170123456',
    );
    for (var i = 20; i >= 0; i--) {
      await store.record(
        moto.id,
        Fix(
          lat: 14.791 - (20 - i) * 0.004,
          lng: -16.926 - (20 - i) * 0.003,
          time: now.subtract(Duration(minutes: i)),
          speedKmh: 42,
          heading: 215,
          battery: 86,
        ),
        synced: true,
      );
    }
    final boat = await store.addTracker(
      name: 'Pirogue Yaay Fatou',
      type: TrackerType.boat,
      protocol: LinkProtocol.osmand,
      identifier: 'pirogue-01',
    );
    await store.record(
      boat.id,
      Fix(
        lat: 14.98,
        lng: -17.3,
        time: now.subtract(const Duration(minutes: 40)),
        speedKmh: 12,
      ),
      synced: true,
    );
    return store;
  }

  testWidgets('écran de connexion', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1280)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(() async {
      final s = AppStore(
        db: await memoryDatabase(),
        places: const PlaceIndex([]),
        backend: fakeBackend(FakeApiServer(), FakeAuth()),
      );
      await s.load();
      return s;
    }))!;
    await tester.pumpWidget(ToppApp(store: store));
    await tester.pump();
    // Premier lancement : le choix du domaine vient avant la connexion.
    expect(find.text('Que voulez-vous suivre ?'), findsOneWidget);
    if (autoUpdateGoldenFiles) {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('captures/light_00_domaine.png'),
      );
    }
    await tester.tap(find.textContaining('Élevage', findRichText: true));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(find.text('Bienvenue sur Topp'), findsOneWidget);
    if (autoUpdateGoldenFiles) {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('captures/light_0_connexion.png'),
      );
    }
    store.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  for (final brightness in Brightness.values) {
    testWidgets('tous les écrans, thème ${brightness.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(720, 1280)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      // De vraies ombres sur les captures, au lieu d'un contour noir.
      debugDisableShadows = false;
      final store = (await tester.runAsync(seededStore))!;
      await tester.pumpWidget(ToppApp(store: store));

      Future<void> shot(String name) async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        if (autoUpdateGoldenFiles) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('captures/${brightness.name}_$name.png'),
          );
        }
      }

      await shot('1_carte');
      // Échoue si le panneau recouvre le bouton.
      await tester.tap(find.byTooltip('Voir tous les traceurs'));
      await tester.pump();
      await tester.tap(find.text('Jakarta de Modou'));
      await tester.pump();
      await shot('2_fiche');
      await tester.drag(find.text('Jakarta de Modou'), const Offset(0, -320));
      await shot('3_fiche_ouverte');
      for (final (i, tab) in ['Alertes', 'Services', 'Réglages'].indexed) {
        await tester.tap(find.text(tab).last);
        await tester.pump();
        await shot('${i + 4}_${tab == 'Réglages' ? 'reglages' : tab.toLowerCase()}');
      }
      await tester.tap(find.text('Ajouter'));
      await tester.pump();
      await shot('7_ajouter');
      await tester.tap(find.text('Continuer'));
      await tester.pump();
      await shot('8_appareil');

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(store.db.close);
      debugDisableShadows = true;
    });
  }
}
