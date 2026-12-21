import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:topp/app.dart';
import 'package:topp/data/app_store.dart';
import 'package:topp/domain/app_domain.dart';
import 'package:topp/domain/phone_number.dart';
import 'package:topp/domain/place.dart';

import 'fakes.dart';

void main() {
  group('numéros sénégalais', () {
    test('accepte les écritures courantes', () {
      for (final input in [
        '77 123 45 67',
        '771234567',
        '+221 77 123 45 67',
        '00221771234567',
        '221-77-123-45-67',
      ]) {
        expect(normalizeSenegalMobile(input), '+221771234567', reason: input);
      }
    });

    test('refuse un fixe ou un numéro incomplet', () {
      expect(normalizeSenegalMobile('33 821 00 00'), isNull);
      expect(normalizeSenegalMobile('77 123 45'), isNull);
      expect(normalizeSenegalMobile('+33 6 12 34 56 78'), isNull);
    });

    test('s’affiche par groupes', () {
      expect(formatSenegalMobile('+221771234567'), '+221 77 123 45 67');
    });
  });

  testWidgets('connexion par SMS jusqu’à l’accueil', (tester) async {
    final db = (await tester.runAsync(memoryDatabase))!;
    final auth = FakeAuth();
    final store = AppStore(
      db: db,
      places: const PlaceIndex([]),
      backend: fakeBackend(FakeApiServer(), auth),
    );
    await tester.runAsync(store.load);
    await tester.runAsync(() => store.setDomain(AppDomain.elevage));
    await tester.pumpWidget(ToppApp(store: store));
    expect(find.text('Bienvenue sur Topp'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '33 821 00 00');
    await tester.tap(find.text('Recevoir le code'));
    await tester.pump();
    expect(find.textContaining('9 chiffres'), findsOneWidget);
    expect(auth.codesSentTo, isEmpty);

    await tester.enterText(find.byType(TextField), '77 000 00 01');
    await tester.tap(find.text('Recevoir le code'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(auth.codesSentTo, ['+221770000001']);
    expect(find.textContaining('+221 77 000 00 01'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    expect(find.text('Code incorrect ou expiré.'), findsOneWidget);

    await tester.runAsync(() async {
      await store.verifyCode('+221770000001', '123456');
      await pumpEventQueue(times: 50);
    });
    await tester.pump();
    expect(find.text('Bienvenue sur Topp'), findsNothing);
    expect(find.text('Suivre'), findsOneWidget);

    store.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  });
}
