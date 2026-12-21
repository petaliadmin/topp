"""Construit assets/fonts/ToppIcons.ttf à partir des icônes SVG de l'identité.

Les icônes sont dessinées au trait (grille 24, trait 2). Une police ne
connaît que des formes pleines : picosvg transforme chaque trait en contour,
puis fontTools assemble la police. Usage :

    pip install picosvg fonttools
    python3 tool/brand/build_icon_font.py
"""
import pathlib
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from picosvg.svg import SVG

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / 'tool/brand/icones'
OUT = ROOT / 'assets/fonts/ToppIcons.ttf'
# Ordre FIXE : chaque icône garde son code (lib/core/topp_icons.dart).
NAMES = ['zebu', 'belier', 'pirogue', 'moto', 'mil', 'eau', 'famille', 'zone', 'repere']
FIRST = 0xE000
UPM = 1200
SCALE = UPM / 24


def glyph(svg_path: pathlib.Path):
    pico = SVG.parse(str(svg_path)).topicosvg()
    pen = TTGlyphPen(None)
    # y vers le haut dans une police : on retourne la grille.
    flipped = TransformPen(Cu2QuPen(pen, max_err=1, reverse_direction=True),
                           (SCALE, 0, 0, -SCALE, 0, UPM))
    for shape in pico.shapes():
        parse_path(shape.d, flipped)
    return pen.glyph()


def main():
    order = ['.notdef'] + NAMES
    glyphs = {'.notdef': TTGlyphPen(None).glyph()}
    for name in NAMES:
        glyphs[name] = glyph(SRC / f'{name}.svg')
    fb = FontBuilder(UPM, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap({FIRST + i: n for i, n in enumerate(NAMES)})
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({n: (UPM, 0) for n in order})
    fb.setupHorizontalHeader(ascent=UPM, descent=0)
    fb.setupNameTable({'familyName': 'ToppIcons', 'styleName': 'Regular'})
    fb.setupOS2(sTypoAscender=UPM, sTypoDescender=0, usWinAscent=UPM, usWinDescent=0)
    fb.setupPost()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    fb.save(str(OUT))
    print(f'{OUT.relative_to(ROOT)} : {len(NAMES)} icônes')


if __name__ == '__main__':
    main()
