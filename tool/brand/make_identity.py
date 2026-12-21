"""Génère les SVG de l'identité Topp (logo, icône d'app, motif, icônes)."""
import math, os
OUT = '/home/claude/brand/svg'
C = dict(indigo='#24307A', laterite='#B54A24', soleil='#F2B134', sable='#F7F1E7',
         nuit='#1C1712', vert='#1D7347', vert_clair='#62D29B')

def pin_path(cx, cy, r, tip_y):
    """Repère : cercle prolongé par deux tangentes jusqu'à la pointe."""
    d = tip_y - cy
    a = math.asin(r / d)              # demi-angle au sommet
    # points de tangence (côtés gauche et droit)
    phi = math.pi / 2 - a             # angle depuis la verticale descendante
    tx = r * math.sin(phi + 0) if False else r * math.cos(a)
    ty = r * math.sin(a)
    lx, ly = cx - tx, cy + ty
    rx_, ry_ = cx + tx, cy + ty
    return (f'M{cx:.1f} {tip_y:.1f} L{lx:.1f} {ly:.1f} '
            f'A{r} {r} 0 1 1 {rx_:.1f} {ry_:.1f} Z')

def lozenge(cx, cy, w, h):
    return f'M{cx} {cy-h} L{cx+w} {cy} L{cx} {cy+h} L{cx-w} {cy} Z'

def mark(body, eye, core, stripe1, stripe2, size=512, cy=212, r=164, tip=478, bg=None):
    """Le repère tissé : un repère, un œil en losange (motif tissé manjak),
    une pointe rayée comme la proue d'une pirogue."""
    p = pin_path(256, cy, r, tip)
    h = tip - (cy - r)
    defs = f'<clipPath id="pin"><path d="{p}"/></clipPath>'
    parts = []
    if bg: parts.append(f'<rect width="{size}" height="{size}" fill="{bg}"/>')
    parts.append(f'<path d="{p}" fill="{body}"/>')
    y1, t1 = tip - 0.248*h, 0.058*h
    y2 = tip - 0.157*h
    parts.append(f'<g clip-path="url(#pin)">'
                 f'<rect x="0" y="{y1:.1f}" width="{size}" height="{t1:.1f}" fill="{stripe1}"/>'
                 f'<rect x="0" y="{y2:.1f}" width="{size}" height="{size}" fill="{stripe2}"/></g>')
    parts.append(f'<path d="{lozenge(256, cy, round(0.51*r,1), round(0.63*r,1))}" fill="{eye}"/>')
    parts.append(f'<path d="{lozenge(256, cy, round(0.22*r,1), round(0.27*r,1))}" fill="{core}"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}">'
            f'<defs>{defs}</defs>{"".join(parts)}</svg>')

def wordmark(ink, eye, w=1000):
    """« topp » géométrique : traits de 58, le « o » a un œil en losange."""
    s = 58      # épaisseur
    base = 300  # ligne de base
    xh = 200    # hauteur d'x
    els = []
    # t : fût, barre, pied arrondi
    els.append(f'<path d="M60 {base-xh-70} h{s} v{xh+70-60} a30 30 0 0 0 30 30 h22 v{s} h-28 a{s+30} {s+30} 0 0 1 -{s+24} -{s+24} Z" fill="{ink}"/>')
    els.append(f'<rect x="20" y="{base-xh}" width="150" height="{s-6}" fill="{ink}"/>')
    # o : anneau extérieur, œil losange
    ox, oy, orad = 318, base - xh/2, xh/2 + 4
    els.append(f'<path fill-rule="evenodd" fill="{ink}" d="M{ox-orad} {oy} a{orad} {orad} 0 1 0 {2*orad} 0 a{orad} {orad} 0 1 0 -{2*orad} 0 Z {lozenge(ox, oy, 44, 56)}"/>')
    els.append(f'<path d="{lozenge(ox, oy, 18, 23)}" fill="{eye}"/>')
    # p, p : fût descendant + anneau
    for px in (462, 702):
        cx = px + s + 70
        els.append(f'<rect x="{px}" y="{base-xh-4}" width="{s}" height="{xh+4+110}" rx="0" fill="{ink}"/>')
        r_out, r_in = xh/2 + 4, xh/2 + 4 - s
        els.append(f'<path fill-rule="evenodd" fill="{ink}" d="M{cx-r_out} {oy} a{r_out} {r_out} 0 1 0 {2*r_out} 0 a{r_out} {r_out} 0 1 0 -{2*r_out} 0 Z M{cx-r_in} {oy} a{r_in} {r_in} 0 1 0 {2*r_in} 0 a{r_in} {r_in} 0 1 0 -{2*r_in} 0 Z"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} 420">{"".join(els)}</svg>')

def lockup(ink, mark_svg_inner, w=1500):
    pass

def write(name, svg):
    with open(os.path.join(OUT, name), 'w') as f: f.write(svg)

write('topp-repere.svg', mark(C['indigo'], C['sable'], C['vert'], C['soleil'], C['laterite']))
write('topp-repere-sombre.svg', mark(C['sable'], C['indigo'], C['vert_clair'], C['soleil'], C['laterite']))
write('topp-repere-mono.svg', mark(C['nuit'], '#FFFFFF', C['nuit'], '#FFFFFF', C['nuit']))
write('topp-mot.svg', wordmark(C['nuit'], C['vert']))
write('topp-mot-clair.svg', wordmark(C['sable'], C['vert_clair']))
# Icône d'app : fond indigo, repère sable
write('topp-icone-app.svg', mark(C['sable'], C['indigo'], C['vert_clair'], C['soleil'], C['laterite'], bg=C['indigo'], cy=206, r=142, tip=438).replace('viewBox="0 0 512 512"','viewBox="0 0 512 512"'))

# ---------------------------------------------------------------- icônes
# Grille 24, trait 2, bouts et angles arrondis, couleur héritée (currentColor).
ICONS = {
  'zebu': ['M8.5 8.6C6 8.6 4 7.2 3.4 4', 'M15.5 8.6c2.5 0 4.5-1.4 5.1-4.6',
           'M8 8.5h8l-1.1 9.2a2.9 2.9 0 0 1-5.8 0Z', 'M8.2 11 5.2 12.2', 'M15.8 11l3 1.2'],
  'belier': ['M10.2 8.4C9.2 5 4.4 5 4.4 8.8a2.7 2.7 0 0 0 4.8 1.7', 'M13.8 8.4c1-3.4 5.8-3.4 5.8.4a2.7 2.7 0 0 1-4.8 1.7',
             'M10 8.4h4l-.6 9.4a1.4 1.4 0 0 1-2.8 0Z'],
  'pirogue': ['M2.5 12.5c3 1.6 6 2.2 9.5 2.2s6.5-.6 9.5-2.2l-2.2 4.6c-2.3 1-4.7 1.4-7.3 1.4s-5-.4-7.3-1.4Z',
              'M5.6 16h12.8', 'M17.5 13.6V5l-3.5 1.6 3.5 1.6'],
  'moto': ['M5.5 19.5a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z', 'M18.5 19.5a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z',
           'M5.5 16.5 9 11h5.5l2.2 5.5', 'M13.5 6.5h2.6l2.4 10', 'M9 11 8 9H4.5'],
  'mil': ['M12 21V10', 'M12 3.2c-1.6 1.7-1.6 5 0 6.8 1.6-1.8 1.6-5.1 0-6.8Z',
          'M12 14.5c-2.6 0-4.7-1.6-5.6-4.2', 'M12 17.5c2.6 0 4.7-1.6 5.6-4.2'],
  'eau': ['M12 3.5s5.5 6 5.5 9.8a5.5 5.5 0 0 1-11 0c0-3.8 5.5-9.8 5.5-9.8Z', 'M9.6 14.2a2.6 2.6 0 0 0 2.2 2.4'],
  'famille': ['M9 9a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z', 'M17 12a2.2 2.2 0 1 0 0-4.4 2.2 2.2 0 0 0 0 4.4Z',
              'M3.5 21v-3.2a5.5 5.5 0 0 1 11 0V21', 'M14.2 21v-2a2.9 2.9 0 0 1 5.8 0v2'],
  'zone': ['M4 8.2 11 4l9 4-1.8 10L7.2 20Z', 'M12 9.2l2.2 3-2.2 3-2.2-3Z'],
  'repere': ['M12 21.5s6.5-6.4 6.5-11.3a6.5 6.5 0 0 0-13 0C5.5 15.1 12 21.5 12 21.5Z', 'M12 6.8l2.4 3.4-2.4 3.4-2.4-3.4Z'],
}
LABELS = {'zebu':'Élevage, troupeau','belier':'Petit bétail (bélier ladoum, mouton, chèvre)','pirogue':'Pêche, pirogue',
  'moto':'Moto Jakarta','mil':'Agriculture, champ','eau':'Point d’eau','famille':'Famille',
  'zone':'Zone (pâturage, quai)','repere':'Position, repère'}
os.makedirs(OUT + '/icones', exist_ok=True)
for name, paths in ICONS.items():
    body = ''.join(f'<path d="{d}"/>' for d in paths)
    write(f'icones/{name}.svg', '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
          'stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' + body + '</svg>')

# ---------------------------------------------------------------- motif
def motif(w=480, h=48, unit=24):
    """Frise de dents (proue de pirogue, bordure de pagne tissé)."""
    cols = [C['indigo'], C['soleil'], C['laterite']]
    els = [f'<rect width="{w}" height="{h}" fill="{C["sable"]}"/>']
    for i in range(w // unit):
        x = i * unit; c = cols[i % 3]
        els.append(f'<path d="M{x} {h} L{x+unit/2} {h/2} L{x+unit} {h} Z" fill="{c}"/>')
        els.append(f'<path d="M{x} 0 L{x+unit/2} {h/2-6} L{x+unit} 0 Z" fill="{cols[(i+1)%3]}"/>')
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}">{"".join(els)}</svg>'
write('topp-frise.svg', motif())

# ---------------------------------------------------------------- signature
def lockup(dark=False, w=1460, h=512):
    m = mark(C['sable'] if dark else C['indigo'], C['indigo'] if dark else C['sable'],
             C['vert_clair'] if dark else C['vert'], C['soleil'], C['laterite'])
    word = wordmark(C['sable'] if dark else C['nuit'], C['vert_clair'] if dark else C['vert'])
    inner_m = re.sub(r'^<svg[^>]*>|</svg>$', '', m)
    inner_w = re.sub(r'^<svg[^>]*>|</svg>$', '', word)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}">'
            f'<svg x="0" y="0" width="512" height="512" viewBox="0 0 512 512">{inner_m}</svg>'
            f'<svg x="470" y="86" width="980" height="412" viewBox="0 0 1000 420">{inner_w}</svg></svg>')
import re
write('topp-signature.svg', lockup())
write('topp-signature-clair.svg', lockup(dark=True))
