"""Icône Android (adaptative, monochrome, anciennes tailles) et écran de
démarrage, tirés du repère tissé. Usage : python3 tool/brand/build_android_icons.py
(il faut rsvg-convert pour les PNG)."""
import math, pathlib, subprocess, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
RES = ROOT / 'android/app/src/main/res'
INDIGO, SABLE, SABLE_SOMBRE = '#FF24307A', '#FFF7F1E7', '#FF16120E'
SOLEIL, LATERITE = '#FFF2B134', '#FFB54A24'
# Graine de Pétalia : vert, éclairci sur l'indigo et les fonds sombres.
VERT, VERT_CLAIR = '#FF1D7347', '#FF62D29B'
CX, CY, R, TIP = 256.0, 212.0, 164.0, 478.0


def tf(x, y, s, ox, oy):
    return ox + (x - CX) * s, oy + (y - CY) * s


def pin(s, ox, oy):
    a = math.asin(R / (TIP - CY))
    tx, ty = R * math.cos(a), R * math.sin(a)
    (px, py), (lx, ly), (rx, ry) = tf(CX, TIP, s, ox, oy), tf(CX - tx, CY + ty, s, ox, oy), tf(CX + tx, CY + ty, s, ox, oy)
    return f'M{px:.2f},{py:.2f} L{lx:.2f},{ly:.2f} A{R*s:.2f},{R*s:.2f} 0 1,1 {rx:.2f},{ry:.2f} Z'


def loz(w, h, s, ox, oy):
    pts = [tf(CX, CY - h, s, ox, oy), tf(CX + w, CY, s, ox, oy), tf(CX, CY + h, s, ox, oy), tf(CX - w, CY, s, ox, oy)]
    return 'M' + ' L'.join(f'{x:.2f},{y:.2f}' for x, y in pts) + ' Z'


def rect(y0, y1, s, ox, oy):
    _, a = tf(CX, y0, s, ox, oy)
    _, b = tf(CX, y1, s, ox, oy)
    return f'M0,{a:.2f} L108,{a:.2f} L108,{b:.2f} L0,{b:.2f} Z'


def mark_paths(s, ox, oy, body, eye, core):
    h = TIP - (CY - R)
    return [
        ('path', body, pin(s, ox, oy)),
        ('clip', None, pin(s, ox, oy)),
        ('path', SOLEIL, rect(TIP - 0.248 * h, TIP - 0.19 * h, s, ox, oy)),
        ('path', LATERITE, rect(TIP - 0.157 * h, TIP + 10, s, ox, oy)),
        ('endclip', None, None),
        ('path', eye, loz(0.51 * R, 0.63 * R, s, ox, oy)),
        ('path', core, loz(0.22 * R, 0.27 * R, s, ox, oy)),
    ]


def vector(items, size=108):
    out = ['<?xml version="1.0" encoding="utf-8"?>',
           '<!-- Généré par tool/brand/build_android_icons.py : ne pas modifier à la main. -->',
           '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
           f'    android:width="{size}dp" android:height="{size}dp"',
           f'    android:viewportWidth="{size}" android:viewportHeight="{size}">']
    for kind, color, d in items:
        if kind == 'path':
            out.append(f'    <path android:fillColor="{color}" android:pathData="{d}"/>')
        elif kind == 'clip':
            out.append(f'    <group>\n        <clip-path android:pathData="{d}"/>')
        elif kind == 'endclip':
            out.append('    </group>')
        elif kind == 'hole':
            out.append(f'    <path android:fillColor="{color}" android:fillType="evenOdd" android:pathData="{d}"/>')
    out.append('</vector>')
    # Les tracés à l'intérieur du groupe sont indentés d'un cran.
    text = '\n'.join(out)
    return text.replace('    <group>\n        <clip-path', '    <group>\n        <clip-path') + '\n'


def main():
    # Zone sûre de l'icône adaptative : un cercle de 66 dp sur 108.
    s = 60 / (TIP - (CY - R))
    oy = 54 - 30 + (CY - (CY - R)) * s
    (RES / 'drawable').mkdir(exist_ok=True)
    (RES / 'drawable/ic_launcher_foreground.xml').write_text(
        vector(mark_paths(s, 54, oy, SABLE, INDIGO, VERT_CLAIR)))
    mono = [('hole', '#FFFFFFFF', pin(s, 54, oy) + ' ' + loz(0.51 * R, 0.63 * R, s, 54, oy)),
            ('path', '#FFFFFFFF', loz(0.22 * R, 0.27 * R, s, 54, oy))]
    (RES / 'drawable/ic_launcher_monochrome.xml').write_text(vector(mono))
    # Écran de démarrage : repère indigo (clair) ou sable (sombre), 96 dp.
    s2 = 96 / (TIP - (CY - R))
    oy2 = 54 - 48 + R * s2
    (RES / 'drawable/ic_splash_mark.xml').write_text(
        vector(mark_paths(s2, 54, oy2, INDIGO, SABLE, VERT)))
    (RES / 'drawable-night').mkdir(exist_ok=True)
    (RES / 'drawable-night/ic_splash_mark.xml').write_text(
        vector(mark_paths(s2, 54, oy2, SABLE, INDIGO, VERT_CLAIR)))

    # Anciens lanceurs (Android 7 et avant) : PNG carré arrondi.
    svg = (ROOT / 'tool/brand/topp-icone-app.svg').read_text()
    rounded = svg.replace('<rect width="512" height="512"', '<rect width="512" height="512" rx="112"')
    with tempfile.TemporaryDirectory() as tmp:
        src = pathlib.Path(tmp) / 'icone.svg'
        src.write_text(rounded)
        for folder, px in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
            subprocess.run(['rsvg-convert', '-w', str(px), '-h', str(px), str(src), '-o',
                            str(RES / f'mipmap-{folder}/ic_launcher.png')], check=True)
    print('Icônes et écran de démarrage générés.')


if __name__ == '__main__':
    main()
