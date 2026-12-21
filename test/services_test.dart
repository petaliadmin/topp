import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/services.dart';
import 'package:topp/domain/tracker.dart';
import 'package:topp/features/services/services_page.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  Future<AppStore> storeWith(
    WidgetTester tester, {
    required bool vehicle,
  }) async => (await tester.runAsync(() async {
    final store = AppStore(
      db: await memoryDatabase(),
      places: PlaceIndex.fromJson(
        File('assets/places.json').readAsStringSync(),
      ),
    );
    await store.load();
    await store.setDomain(AppDomain.elevage);
    if (vehicle) {
      final moto = await store.addTracker(
        name: 'Jakarta de Modou',
        type: TrackerType.moto,
        protocol: LinkProtocol.h02,
        identifier: '9170123456',
      );
      await store.record(moto.id, fix, synced: true);
    }
    await store.addTracker(
      name: 'Awa',
      type: TrackerType.person,
      protocol: LinkProtocol.osmand,
      identifier: 'awa-telephone',
    );
    return store;
  }))!;

  testWidgets('une crevaison part avec la position de la moto', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(720, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = await storeWith(tester, vehicle: true);

    await tester.pumpWidget(MaterialApp(home: ServicesPage(store: store)));
    await tester.tap(find.text('Crevaison'));
    await tester.pumpAndSettle();

    // La personne suivie n'est pas proposée comme véhicule.
    expect(find.widgetWithText(ChoiceChip, 'Jakarta de Modou'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Awa'), findsNothing);
    expect(find.textContaining('Signal du véhicule'), findsOneWidget);
    expect(find.text('Envoyer sur WhatsApp'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    store.dispose();
    await tester.runAsync(store.db.close);
  });

  testWidgets('un éleveur sans véhicule ne voit pas le dépannage', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(720, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = await storeWith(tester, vehicle: false);

    await tester.pumpWidget(MaterialApp(home: ServicesPage(store: store)));
    await tester.pump();
    expect(find.text('En panne sur la route ?'), findsNothing);
    expect(find.text('Entretien et démarches'), findsNothing);
    // L'achat et la pose de traceurs restent proposés à tous.
    await tester.scrollUntilVisible(
      find.text('Faire poser un boîtier'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Traceur moto'), findsOneWidget);
    expect(find.text('Faire poser un boîtier'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    store.dispose();
    await tester.runAsync(store.db.close);
  });
}
