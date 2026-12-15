"""Génère le logo, les icônes Android et les illustrations de Topp.

    python tool/brand/generate_brand.py <dossier material_fonts de Flutter>

Le dossier se trouve dans <flutter>/bin/cache/artifacts/material_fonts.
Tout est dessiné ici, sans fichier source externe : modifier les formes ou les
couleurs ci-dessous, relancer, et tout est à jour.
"""

import math
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
MATERIAL = Path(sys.argv[1]) if len(sys.argv) > 1 else None

SUN = (255, 199, 44)
INK = (16, 18, 22)
BLUE = (34, 87, 255)
GREEN = (14, 138, 79)
RED = (217, 45, 32)
SAND = (246, 244, 239)
WHITE = (255, 255, 255)
SS = 4  # suréchantillonnage, pour des bords lisses


def rgba(color, alpha=255):
    return (*color, alpha)


# --------------------------------------------------------------- la marque

# Le repère et ses deux ondes, dans le carré de 108 unités d'une icône
# adaptative Android. Tout tient dans le cercle sûr de 66 unités au centre.
PIN_CX, PIN_CY, PIN_R, PIN_TAIL = 48.0, 52.0, 16.0, 82.0
HOLE_R = 7.0
WAVES = (23.0, 30.0)
WAVE_FROM, WAVE_TO = -80.0, -10.0
WAVE_WIDTH = 4.0
# Les lanceurs rognent l'icône en cercle ou en goutte : on y réduit le dessin.
LAUNCHER_ZOOM = 0.84


def _cubic(p0, p1, p2, p3, steps=40):
    for i in range(steps + 1):
        t = i / steps
        u = 1 - t
        yield (
            u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0],
            u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1],
        )


def pin_outline():
    """Contour du repère, mêmes courbes que le vecteur Android."""
    cx, cy, r, tail = PIN_CX, PIN_CY, PIN_R, PIN_TAIL
    points = list(_cubic((cx, tail), (cx, tail), (cx - r, cy + 14), (cx - r, cy)))
    for i in range(1, 80):
        a = math.pi + math.pi * i / 80  # du côté gauche au côté droit, par le haut
        points.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    points += list(_cubic((cx + r, cy), (cx + r, cy + 14), (cx, tail), (cx, tail)))
    return points


def draw_mark(draw, scale, ox, oy, color, hole=None):
    """Dessine le repère et ses ondes. [hole] colore le centre du repère."""
    def p(x, y):
        return (ox + x * scale, oy + y * scale)

    draw.polygon([p(x, y) for x, y in pin_outline()], fill=color)
    hx, hy = p(PIN_CX, PIN_CY)
    hr = HOLE_R * scale
    if hole is not None:
        draw.ellipse((hx - hr, hy - hr, hx + hr, hy + hr), fill=hole)
    width = WAVE_WIDTH * scale
    for radius in WAVES:
        rr = radius * scale
        draw.arc(
            (hx - rr, hy - rr, hx + rr, hy + rr),
            WAVE_FROM,
            WAVE_TO,
            fill=color,
            width=round(width),
        )
        for angle in (WAVE_FROM, WAVE_TO):  # bouts arrondis
            a = math.radians(angle)
            ex = hx + (rr - width / 2) * math.cos(a)
            ey = hy + (rr - width / 2) * math.sin(a)
            draw.ellipse(
                (ex - width / 2, ey - width / 2, ex + width / 2, ey + width / 2),
                fill=color,
            )


def finish(image, size):
    return image.resize((size, size) if isinstance(size, int) else size, Image.LANCZOS)


def _zoomed(scale, offset, zoom):
    """Échelle et décalage pour réduire le dessin autour du centre (54, 54)."""
    return scale * zoom, offset + 54 * scale * (1 - zoom)


def icon_square(size, rounded=True, zoom=1.0):
    """Icône pleine : fond jaune, repère noir. Coins arrondis au besoin."""
    big = size * SS
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    if rounded:
        draw.rounded_rectangle((0, 0, big - 1, big - 1), radius=big * 0.23, fill=rgba(SUN))
    else:
        draw.rectangle((0, 0, big, big), fill=rgba(SUN))
    # La zone visible d'une icône adaptative va de 18 à 90 sur 108.
    scale, offset = _zoomed(big / 72, -18 * big / 72, zoom)
    draw_mark(draw, scale, offset, offset, rgba(INK), hole=rgba(SUN))
    return finish(image, size)


def icon_round(size, zoom=1.0):
    big = size * SS
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.ellipse((0, 0, big - 1, big - 1), fill=rgba(SUN))
    scale, offset = _zoomed(big / 72, -18 * big / 72, zoom)
    draw_mark(draw, scale, offset, offset, rgba(INK), hole=rgba(SUN))
    return finish(image, size)


def wordmark(height, dark_text=INK):
    """Icône suivie du nom « topp », en Onest Bold."""
    font = ImageFont.truetype(str(ROOT / "assets/fonts/Onest_700Bold.ttf"), int(height * SS * 0.78))
    big_h = height * SS
    text = "topp"
    bbox = font.getbbox(text)
    text_w = bbox[2] - bbox[0]
    gap = big_h * 0.28
    width = int(big_h + gap + text_w + big_h * 0.05)
    image = Image.new("RGBA", (width, big_h), (0, 0, 0, 0))
    image.alpha_composite(icon_square(big_h), (0, 0))
    draw = ImageDraw.Draw(image)
    ascent, descent = font.getmetrics()
    y = (big_h - (ascent + descent)) / 2 + big_h * 0.02
    draw.text((big_h + gap - bbox[0], y), text, font=font, fill=rgba(dark_text))
    return image.resize((width // SS, height), Image.LANCZOS)


# --------------------------------------------------------- vecteurs Android

def _arc_path(radius):
    a, b = math.radians(WAVE_FROM), math.radians(WAVE_TO)
    x1, y1 = PIN_CX + radius * math.cos(a), PIN_CY + radius * math.sin(a)
    x2, y2 = PIN_CX + radius * math.cos(b), PIN_CY + radius * math.sin(b)
    return f"M{x1:.2f},{y1:.2f} A{radius:g},{radius:g} 0 0 1 {x2:.2f},{y2:.2f}"


def pin_path():
    cx, cy, r, tail, h = PIN_CX, PIN_CY, PIN_R, PIN_TAIL, HOLE_R
    return (
        f"M{cx:g},{tail:g} C{cx:g},{tail:g} {cx - r:g},{cy + 14:g} {cx - r:g},{cy:g} "
        f"A{r:g},{r:g} 0 1 1 {cx + r:g},{cy:g} "
        f"C{cx + r:g},{cy + 14:g} {cx:g},{tail:g} {cx:g},{tail:g} Z "
        f"M{cx - h:g},{cy:g} A{h:g},{h:g} 0 1 0 {cx + h:g},{cy:g} "
        f"A{h:g},{h:g} 0 1 0 {cx - h:g},{cy:g} Z"
    )


def vector_drawable(color, size_dp, viewport=108, translate=0.0, zoom=1.0):
    attributes = ""
    if translate:
        attributes += f' android:translateX="{translate:g}" android:translateY="{translate:g}"'
    if zoom != 1.0:
        attributes += (
            f' android:scaleX="{zoom:g}" android:scaleY="{zoom:g}"'
            ' android:pivotX="54" android:pivotY="54"'
        )
    group_open = f"    <group{attributes}>\n"
    waves = "".join(
        f"""        <path
            android:strokeColor="{color}"
            android:strokeWidth="{WAVE_WIDTH:g}"
            android:strokeLineCap="round"
            android:pathData="{_arc_path(r)}" />
"""
        for r in WAVES
    )
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Généré par tool/brand/generate_brand.py : ne pas modifier à la main. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="{size_dp}dp"
    android:height="{size_dp}dp"
    android:viewportWidth="{viewport}"
    android:viewportHeight="{viewport}">
{group_open}        <path
            android:fillColor="{color}"
            android:fillType="evenOdd"
            android:pathData="{pin_path()}" />
{waves}    </group>
</vector>
"""


def svg_logo():
    waves = "".join(
        f'  <path d="{_arc_path(r)}" fill="none" stroke="#101216" '
        f'stroke-width="{WAVE_WIDTH:g}" stroke-linecap="round"/>\n'
        for r in WAVES
    )
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="18 18 72 72" width="512" height="512">
  <title>Topp</title>
  <rect x="18" y="18" width="72" height="72" rx="16.5" fill="#FFC72C"/>
  <path d="{pin_path()}" fill="#101216" fill-rule="evenodd"/>
{waves}</svg>
"""


# ------------------------------------------------------------ illustrations

def _icon_codes():
    """Codes des icônes, lus dans Icons de Flutter : mêmes noms qu'en Dart."""
    source = MATERIAL.parents[3] / "packages/flutter/lib/src/material/icons.dart"
    pattern = re.compile(r"static const IconData (\w+) = IconData\(0x([0-9a-f]+)")
    return {m[1]: m[2] for m in pattern.finditer(source.read_text(encoding="utf-8"))}


class Canvas:
    """Toile suréchantillonnée, en unités logiques (1 = 1 point Flutter)."""

    def __init__(self, width, height, density):
        self.k = density * SS
        self.size = (width * density, height * density)
        self.image = Image.new("RGBA", (int(width * self.k), int(height * self.k)), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.image)

    def box(self, x0, y0, x1, y1):
        k = self.k
        return (x0 * k, y0 * k, x1 * k, y1 * k)

    def circle(self, cx, cy, r, fill=None, outline=None, width=0):
        self.draw.ellipse(self.box(cx - r, cy - r, cx + r, cy + r), fill=fill, outline=outline,
                          width=round(width * self.k))

    def rect(self, x0, y0, x1, y1, radius, fill=None, outline=None, width=0):
        self.draw.rounded_rectangle(self.box(x0, y0, x1, y1), radius=radius * self.k, fill=fill,
                                    outline=outline, width=round(width * self.k))

    def line(self, points, fill, width):
        self.draw.line([(x * self.k, y * self.k) for x, y in points], fill=fill,
                       width=round(width * self.k), joint="curve")
        for x, y in (points[0], points[-1]):
            self.circle(x, y, width / 2, fill=fill)

    def icon(self, name, cx, cy, size, fill):
        if MATERIAL is None:
            return
        codes = _icon_codes()
        font = ImageFont.truetype(str(MATERIAL / "materialicons-regular.otf"), int(size * self.k))
        self.draw.text((cx * self.k, cy * self.k), chr(int(codes[name], 16)), font=font,
                       fill=fill, anchor="mm")

    def pin(self, cx, top, height, color, hole):
        scale = height / (PIN_TAIL - (PIN_CY - PIN_R))
        ox = cx - PIN_CX * scale
        oy = top - (PIN_CY - PIN_R) * scale
        k = self.k
        self.draw.polygon([((ox + x * scale) * k, (oy + y * scale) * k) for x, y in pin_outline()],
                          fill=color)
        self.circle(ox + PIN_CX * scale, oy + PIN_CY * scale, HOLE_R * scale, fill=hole)

    def save(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        self.image.resize(self.size, Image.LANCZOS).save(path, optimize=True)


def shadow(c, cx, cy, rx, ry):
    c.draw.ellipse(c.box(cx - rx, cy - ry, cx + rx, cy + ry), fill=rgba(INK, 28))


def empty_trackers(c):
    """Une carte, un grand repère et des traceurs qui attendent."""
    c.rect(20, 18, 220, 150, 26, fill=rgba(SAND))
    c.line([(20, 110), (70, 96), (120, 112), (175, 84), (220, 92)], rgba(WHITE), 9)
    c.line([(92, 18), (100, 70), (86, 150)], rgba(WHITE), 7)
    c.line([(20, 110), (70, 96), (120, 112), (175, 84), (220, 92)], rgba(SUN, 150), 2.5)
    for r, a in ((62, 26), (44, 40), (27, 60)):
        c.circle(120, 96, r, outline=rgba(BLUE, a), width=2)
    shadow(c, 120, 118, 20, 5)
    c.pin(120, 38, 80, rgba(INK), rgba(SUN))
    for x, y, name, color in ((56, 58, "two_wheeler", BLUE), (186, 50, "pets", GREEN),
                              (184, 124, "sailing", BLUE)):
        c.circle(x, y + 2, 15, fill=rgba(INK, 22))
        c.circle(x, y, 15, fill=rgba(WHITE), outline=rgba(color), width=3)
        c.icon(name, x, y, 17, rgba(INK))
    for x, y, r in ((36, 34, 3), (208, 28, 2.5), (152, 140, 2.5)):
        c.circle(x, y, r, fill=rgba(SUN))


def all_good(c):
    """Bouclier vert et coche : rien à signaler."""
    for r, a in ((70, 22), (52, 40)):
        c.circle(120, 80, r, fill=rgba(GREEN, a))
    k = c.k
    shield = [(120, 34), (156, 48), (154, 92), (120, 124), (86, 92), (84, 48)]
    c.draw.polygon([(x * k, (y + 3) * k) for x, y in shield], fill=rgba(INK, 30))
    c.draw.polygon([(x * k, y * k) for x, y in shield], fill=rgba(GREEN))
    c.line([(104, 80), (116, 92), (138, 68)], rgba(WHITE), 9)
    for x, y, s in ((58, 44, 10), (184, 40, 8), (190, 112, 11), (52, 116, 7)):
        sparkle(c, x, y, s, rgba(SUN))


def sparkle(c, x, y, s, color):
    k = c.k
    points = []
    for i in range(8):
        r = s if i % 2 == 0 else s * 0.32
        a = math.pi / 4 * i - math.pi / 2
        points.append(((x + r * math.cos(a)) * k, (y + r * math.sin(a)) * k))
    c.draw.polygon(points, fill=color)


def tontine(c):
    """Pièces empilées et un repère : épargner ensemble pour s'équiper."""
    for x, count in ((54, 3), (96, 5), (138, 4)):
        for i in range(count):
            y = 128 - i * 11
            c.draw.ellipse(c.box(x - 22, y - 7, x + 22, y + 7), fill=rgba((214, 160, 20)))
            c.draw.ellipse(c.box(x - 22, y - 10, x + 22, y + 4), fill=rgba(SUN))
            c.draw.ellipse(c.box(x - 14, y - 7, x + 14, y + 1), outline=rgba((214, 160, 20)),
                           width=round(1.5 * c.k))
    shadow(c, 184, 132, 16, 4)
    c.pin(184, 52, 78, rgba(WHITE), rgba(SUN))
    for x, y, s in ((30, 60, 9), (122, 30, 7), (214, 92, 7)):
        sparkle(c, x, y, s, rgba(SUN))


# ------------------------------------------------------------------- sortie

def write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8", newline="\n")


def main():
    res = ROOT / "android/app/src/main/res"
    brand = ROOT / "branding"
    images = ROOT / "assets/images"

    # Icône de lancement : vecteurs adaptatifs et PNG pour les vieux Android.
    write(res / "drawable/ic_launcher_foreground.xml", vector_drawable("#101216", 108, zoom=LAUNCHER_ZOOM))
    write(res / "drawable/ic_launcher_monochrome.xml", vector_drawable("#FFFFFFFF", 108, zoom=LAUNCHER_ZOOM))
    write(res / "drawable/ic_notification.xml",
          vector_drawable("#FFFFFFFF", 24, viewport=72, translate=-18))
    for folder, size in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144),
                         ("xxxhdpi", 192)):
        icon_square(size, zoom=LAUNCHER_ZOOM).save(
            res / f"mipmap-{folder}/ic_launcher.png", optimize=True)
        icon_round(size, zoom=LAUNCHER_ZOOM).save(
            res / f"mipmap-{folder}/ic_launcher_round.png", optimize=True)

    # Sources de la marque, hors application.
    brand.mkdir(exist_ok=True)
    write(brand / "topp_logo.svg", svg_logo())
    icon_square(1024, rounded=False).save(brand / "topp_icon_1024.png", optimize=True)
    icon_square(512, rounded=False).save(brand / "play_store_512.png", optimize=True)
    wordmark(160).save(brand / "topp_wordmark.png", optimize=True)
    wordmark(160, dark_text=WHITE).save(brand / "topp_wordmark_dark.png", optimize=True)

    # Images de l'application, en 1x, 2x et 3x.
    for density, folder in ((1, ""), (2, "2.0x/"), (3, "3.0x/")):
        (images / folder).mkdir(parents=True, exist_ok=True)
        icon_square(40 * density).save(images / f"{folder}logo.png", optimize=True)
        wordmark(40 * density).save(images / f"{folder}wordmark.png", optimize=True)
        wordmark(40 * density, dark_text=WHITE).save(
            images / f"{folder}wordmark_dark.png", optimize=True)
        for name, painter, size in (("empty_trackers", empty_trackers, (240, 168)),
                                    ("all_good", all_good, (240, 160)),
                                    ("tontine", tontine, (240, 160))):
            canvas = Canvas(*size, density)
            painter(canvas)
            canvas.save(images / f"{folder}{name}.png")
    print("Marque générée.")


if __name__ == "__main__":
    main()
