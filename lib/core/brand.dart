import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Le repère tissé, logo de Topp : une épingle de carte, un œil en losange
/// (pagne manjak) avec la graine verte de Pétalia au cœur, et une pointe
/// rayée comme la proue d'une pirogue.
/// Dessiné ici plutôt qu'en image : net à toute taille, sans fichier.
class ToppMark extends StatelessWidget {
  const ToppMark({this.size = 56, this.onDark = false, super.key});

  final double size;

  /// Sur fond sombre : corps sable, graine vert clair.
  final bool onDark;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Topp',
    image: true,
    child: CustomPaint(
      size: Size.square(size),
      painter: _MarkPainter(onDark: onDark),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter({required this.onDark});

  final bool onDark;

  // Géométrie du fichier topp-repere.svg (grille 512).
  static const _cx = 256.0, _cy = 212.0, _r = 164.0, _tip = 478.0;

  static Path pinPath() {
    final a = asin(_r / (_tip - _cy));
    final tx = _r * cos(a), ty = _r * sin(a);
    return Path()
      ..moveTo(_cx, _tip)
      ..lineTo(_cx - tx, _cy + ty)
      ..arcToPoint(
        Offset(_cx + tx, _cy + ty),
        radius: const Radius.circular(_r),
        largeArc: true,
      )
      ..close();
  }

  static Path lozenge(double w, double h) => Path()
    ..moveTo(_cx, _cy - h)
    ..lineTo(_cx + w, _cy)
    ..lineTo(_cx, _cy + h)
    ..lineTo(_cx - w, _cy)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 512);
    final body = onDark ? ToppColors.sable : ToppColors.indigoMarque;
    final eye = onDark ? ToppColors.indigoMarque : ToppColors.sable;
    final core = onDark ? ToppColors.vertPetaliaClair : ToppColors.vertPetalia;
    final pin = pinPath();
    canvas.drawPath(pin, Paint()..color = body);
    const h = _tip - (_cy - _r);
    canvas
      ..save()
      ..clipPath(pin)
      ..drawRect(
        const Rect.fromLTWH(0, _tip - 0.248 * h, 512, 0.058 * h),
        Paint()..color = ToppColors.soleil,
      )
      ..drawRect(
        const Rect.fromLTWH(0, _tip - 0.157 * h, 512, 512),
        Paint()..color = ToppColors.laterite,
      )
      ..restore()
      ..drawPath(lozenge(0.51 * _r, 0.63 * _r), Paint()..color = eye)
      ..drawPath(lozenge(0.22 * _r, 0.27 * _r), Paint()..color = core);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.onDark != onDark;
}

/// Frise de dents (bordure peinte des pirogues, des pagnes tissés).
/// Une fois par écran au plus, jamais derrière du texte.
class ToppFrise extends StatelessWidget {
  const ToppFrise({this.height = 12, super.key});

  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _FrisePainter()),
    ),
  );
}

class _FrisePainter extends CustomPainter {
  static const _colors = [
    ToppColors.indigoMarque,
    ToppColors.soleil,
    ToppColors.laterite,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.height * 2;
    final count = (size.width / unit).ceil();
    for (var i = 0; i < count; i++) {
      final x = i * unit;
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + unit / 2, 0)
          ..lineTo(x + unit, size.height)
          ..close(),
        Paint()..color = _colors[i % 3],
      );
    }
  }

  @override
  bool shouldRepaint(_FrisePainter old) => false;
}

/// « Une application Pétalia » : la marque mère, en bas des Réglages.
class PetaliaSignature extends StatelessWidget {
  const PetaliaSignature({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text.rich(
      TextSpan(
        text: 'Une application ',
        children: [
          TextSpan(
            text: 'Pétalia',
            style: TextStyle(
              color: scheme.online,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
    );
  }
}
