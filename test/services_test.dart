import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/services.dart';
import 'package:topp/domain/tracker.dart';
import 'package:topp/features/services/services_page.dart';

void main() {
  sqfliteFfiInit();

  final fix = Fix(
    lat: 14.69281,
    lng: -17.44672,
    time: DateTime.utc(2026, 12, 15, 9),
  );

  group('messages', () {
    test('le dépanneur sait quoi apporter et où venir', () {
      final text = assistanceMessage(
        kind: Assistance.fuel,
        vehicle: 'Jakarta de Modou (Moto)',
        place: HelpPlace(description: 'À 2 km de Thiès', fix: fix),
        details: '  5 litres d’essence ',
      );
      expect(text, contains('Carburant'));
      expect(text, contains('Jakarta de Modou'));
      expect(text, contains('À 2 km de Thiès'));
      expect(text, contains('https://maps.google.com/?q=14.69281,-17.44672'));
      expect(text, contains('Précisions : 5 litres d’essence'));
    });

    test('sans position, le message le dit', () {
      final text = assistanceMessage(
        kind: Assistance.tow,
        vehicle: 'non précisé',
      );
      expect(text, contains('position inconnue'));
      expect(text, isNot(contains('Précisions')));
    });

    test('devis et installation', () {
      expect(
        quoteMessage(GpsOffer.moto, city: 'Kaolack'),
        allOf(contains('Traceur moto'), contains('Ville : Kaolack')),
      );
      final install = installationMessage(
        vehicle: TrackerType.car,
        city: 'Parcelles Assainies',
        hasDevice: true,
      );
      expect(install, contains('Voiture'));
      expect(install, contains('J’ai déjà le boîtier.'));
      expect(install, isNot(contains('Quand')));
    });

    test('entretien et démarches', () {
      final text = carServiceMessage(
        service: CarService.inspection,
        vehicle: 'Clio d’Awa (Voiture)',
        city: ' Rufisque ',
        details: 'Avant le 30 janvier',
      );
      expect(text, contains('Visite technique'));
      expect(text, contains('Ville ou quartier : Rufisque'));
      expect(text, contains('Précisions : Avant le 30 janvier'));
      expect(CarService.values.map((s) => s.label).toSet(), hasLength(6));
    });

    test('on ne dépanne ni une personne, ni un troupeau, ni un colis', () {
      expect(canBeTowed(TrackerType.moto), isTrue);
      expect(canBeTowed(TrackerType.tractor), isTrue);
      expect(canBeTowed(TrackerType.person), isFalse);
      expect(canBeTowed(TrackerType.cattle), isFalse);
      expect(canBeTowed(TrackerType.parcel), isFalse);
    });
  });

  testWidgets('une crevaison part avec la position de la moto', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1280)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final launched = <String>[];
    for (final name in [
      'plugins.flutter.io/url_launcher',
      'plugins.flutter.io/url_launcher_android',
    ]) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel(name),
        (call) async {
          final args = call.arguments as Map<Object?, Object?>;
          launched.add(args['url']! as String);
          return true;
        },
      );
    }

    final store = (await tester.runAsync(() async {
      final store = AppStore(
        db: await AppDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          path: inMemoryDatabasePath,
        ),
        places: PlaceIndex.fromJson(
          File('assets/places.json').readAsStringSync(),
        ),
      );
      final moto = await store.addTracker(
        name: 'Jakarta de Modou',
        type: TrackerType.moto,
        protocol: LinkProtocol.h02,
        identifier: '9170123456',
      );
      await store.addTracker(
        name: 'Awa',
        type: TrackerType.person,
        protocol: LinkProtocol.osmand,
        identifier: 'awa',
      );
      await store.record(moto.id, fix, synced: true);
      return store;
    }))!;
    addTearDown(() => tester.runAsync(store.db.close));

    await tester.pumpWidget(MaterialApp(home: ServicesPage(store: store)));
    await tester.tap(find.text('Crevaison'));
    await tester.pumpAndSettle();

    // La personne suivie n'est pas proposée comme véhicule.
    expect(find.widgetWithText(ChoiceChip, 'Jakarta de Modou'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Awa'), findsNothing);
    expect(find.textContaining('Signal du véhicule'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Pas de roue de secours');
    await tester.tap(find.text('Envoyer sur WhatsApp'));
    await tester.pump();

    final url = Uri.decodeComponent(launched.single);
    expect(url, startsWith('https://wa.me/?text='));
    expect(url, contains('Crevaison'));
    expect(url, contains('Jakarta de Modou (Moto)'));
    expect(url, contains('maps.google.com/?q=14.69281,-17.44672'));
    expect(url, contains('Pas de roue de secours'));
  });
}
