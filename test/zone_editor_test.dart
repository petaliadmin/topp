import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';
import 'package:topp/features/map/zone_editor_page.dart';

import 'fakes.dart';

void main() {
  testWidgets('chaque toucher pose un coin ; trois coins suffisent', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(720, 1280)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '/tmp',
        );
    final store = AppStore(
      db: (await tester.runAsync(memoryDatabase))!,
      places: const PlaceIndex([]),
    );
    await tester.runAsync(() => store.setDomain(AppDomain.elevage));
    const herd = Tracker(
      id: 't1',
      name: 'Troupeau de Samba',
      type: TrackerType.cattle,
      protocol: LinkProtocol.phone,
      identifier: 'topp-1',
    );

    await tester.pumpWidget(
      MaterialApp(home: ZoneEditorPage(store: store, tracker: herd)),
    );
    expect(find.textContaining('0/3'), findsOneWidget);
    // Le nom par défaut vient du domaine.
    expect(find.widgetWithText(TextField, 'Pâturage'), findsOneWidget);

    final save = find.widgetWithText(FilledButton, 'Enregistrer la zone');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    // Le haut de l'écran est la carte ; le bas, le panneau de réglage.
    expect(tester.getRect(find.byType(FlutterMap)).bottom, greaterThan(240));
    for (final offset in const [
      Offset(100, 110),
      Offset(260, 110),
      Offset(180, 230),
    ]) {
      await tester.tapAt(offset);
      // Le double toucher sert au zoom : on laisse passer son délai.
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.textContaining('/3'), findsNothing);
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

    // Zone interdite : le nom proposé suit.
    await tester.tap(find.text('Champ interdit'));
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Champ interdit'), findsOneWidget);
    expect(find.text('Alerte s’il y entre.'), findsOneWidget);

    // Enclos de nuit : le nom proposé suit, les heures apparaissent.
    await tester.tap(find.text('Pâturage').first);
    await tester.pump();
    await tester.tap(find.text('Options'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('Seulement à certaines heures'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Seulement à certaines heures'));
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Enclos de nuit'), findsOneWidget);
    expect(find.text('20 h'), findsOneWidget);
    expect(find.text('6 h'), findsOneWidget);

    await tester.tap(find.byTooltip('Annuler le dernier point'));
    await tester.pump();
    expect(find.textContaining('2/3'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.db.close);
  });
}
