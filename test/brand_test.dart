import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:topp/core/brand.dart';
import 'package:topp/core/theme.dart';
import 'package:topp/core/topp_icons.dart';
import 'package:topp/domain/tracker.dart';

/// Contraste WCAG entre deux couleurs opaques.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

double max(double a, double b) => a > b ? a : b;
double min(double a, double b) => a < b ? a : b;

void main() {
  for (final brightness in Brightness.values) {
    test('le thème ${brightness.name} respecte les contrastes du guide', () {
      final s = toppTheme(brightness).colorScheme;
      for (final ground in [
        s.surface,
        s.surfaceContainerLowest,
        s.surfaceContainerHighest,
      ]) {
        expect(contrast(s.onSurface, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(s.onSurfaceVariant, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(s.primary, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(s.error, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(s.online, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(s.warning, ground), greaterThanOrEqualTo(4.5));
        // Bords qui ont un sens : 3:1.
        expect(contrast(s.outline, ground), greaterThanOrEqualTo(3));
      }
      expect(contrast(s.onPrimary, s.primary), greaterThanOrEqualTo(4.5));
      expect(contrast(s.onErrorContainer, s.errorContainer),
          greaterThanOrEqualTo(4.5));
    });
  }

  test('les sujets du terrain ont les icônes Topp', () {
    expect(TrackerType.cattle.icon, ToppIcons.zebu);
    expect(TrackerType.animal.icon, ToppIcons.belier);
    expect(TrackerType.boat.icon, ToppIcons.pirogue);
    expect(TrackerType.moto.icon, ToppIcons.moto);
    expect(ToppIcons.zebu.fontFamily, 'ToppIcons');
  });

  testWidgets('le logo et la frise se dessinent dans les deux thèmes', (
    tester,
  ) async {
    for (final onDark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [ToppMark(size: 64, onDark: onDark), const ToppFrise()],
          ),
        ),
      );
      expect(find.bySemanticsLabel('Topp'), findsOneWidget);
      expect(tester.getSize(find.byType(ToppMark)), const Size(64, 64));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('la signature nomme Pétalia, en vert', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: toppTheme(Brightness.light),
        home: const Scaffold(body: PetaliaSignature()),
      ),
    );
    expect(find.textContaining('Une application Pétalia', findRichText: true),
        findsOneWidget);
    expect(ToppColors.succes, ToppColors.vertPetalia);
  });
}
