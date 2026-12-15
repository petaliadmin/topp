import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/core/theme.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/place.dart';
import 'package:topp/features/add/add_tracker_page.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('reconnaît un boîtier à partir de son message', (tester) async {
    final db = await tester.runAsync(
      () => AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      ),
    );
    final store = AppStore(
      db: db!,
      places: const PlaceIndex([Place('Thiès', 14.791, -16.926)]),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: toppTheme(Brightness.light),
        home: AddTrackerPage(store: store),
      ),
    );

    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.scrollUntilVisible(
      field,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      field,
      '*HQ,9170123456,V1,120530,A,1447.4600,N,01655.5600,W,012.50,090,151226,F#',
    );
    await tester.scrollUntilVisible(
      find.text('Reconnaître'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Reconnaître'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.textContaining('tout près de Thiès'), findsOneWidget);

    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(find.text('9170123456'), findsOneWidget);
  });

  testWidgets('suivre une personne exige son accord', (tester) async {
    final db = await tester.runAsync(
      () => AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      ),
    );
    final store = AppStore(db: db!, places: const PlaceIndex([]));
    await tester.pumpWidget(
      MaterialApp(home: AddTrackerPage(store: store)),
    );
    FilledButton button() =>
        tester.widget(find.widgetWithText(FilledButton, 'Continuer'));

    await tester.tap(find.text('Personne'));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNotNull);
  });
}
