import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/app.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

void main() {
  sqfliteFfiInit();

  setUpAll(() async {
    final onest = FontLoader('Onest');
    for (final w in ['400Regular', '500Medium', '600SemiBold', '700Bold']) {
      onest.addFont(rootBundle.load('assets/fonts/Onest_$w.ttf'));
    }
    await onest.load();
    // Le cache des cartes demande un dossier à Android, absent des tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => Directory.systemTemp.createTempSync('topp').path,
        );
  });

  testWidgets('la carte suit le traceur choisi jusqu’au premier geste', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(720, 1280)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(() async {
      final store = AppStore(
        db: await AppDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          path: inMemoryDatabasePath,
        ),
        places: const PlaceIndex([Place('Thiès', 14.791, -16.926)]),
      );
      final moto = await store.addTracker(
        name: 'Moto test',
        type: TrackerType.moto,
        protocol: LinkProtocol.h02,
        identifier: '9170123456',
      );
      await store.record(
        moto.id,
        Fix(lat: 14.79, lng: -16.92, time: DateTime.now(), speedKmh: 30),
        synced: true,
      );
      return store;
    }))!;
    await tester.pumpWidget(ToppApp(store: store));
    await tester.pump();

    expect(find.byTooltip('Ma position'), findsOneWidget);
    expect(find.byTooltip('Zoomer'), findsOneWidget);
    await tester.tap(find.byTooltip('Zoomer'));
    await tester.pump();

    await tester.tap(find.text('Moto test'));
    await tester.pump();
    expect(find.byTooltip('La carte suit ce traceur'), findsOneWidget);

    await tester.drag(find.byType(FlutterMap), const Offset(80, 60));
    await tester.pump();
    expect(find.byTooltip('Suivre ce traceur'), findsOneWidget);

    await tester.tap(find.byTooltip('Suivre ce traceur'));
    await tester.pump();
    expect(find.byTooltip('La carte suit ce traceur'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.db.close);
  });
}
