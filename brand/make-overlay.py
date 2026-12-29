#!/usr/bin/env python3
"""Draws every image that replaces an upstream one. Run after changing the logo.
Usage: make-overlay.py <upstream desktop source> <upstream Android source>"""
import re, subprocess, sys, shutil
from pathlib import Path
desk, andr = map(Path, sys.argv[1:3])
here = Path(__file__).parent; out = here / 'overlay'
src = (here / 'logo/SVG/tunnelD-horizontal-colour.svg').read_text()
paths = re.findall(r' d="([^"]+)"', src)
D, BAR, W1, W2 = paths
INK, MINT, WHITE = '#0E1A40', '#12E0A8', '#FFFFFF'

def svg(w, h, body): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}">{body}</svg>'
def mark(x, y, size, a, b=None):  # the mark is 200 x 216 with its corner at 28,20
    k = size / 216
    return f'<g transform="translate({x + (size - 200 * k) / 2:.3f} {y}) scale({k:.5f}) translate(-28 -20)"><path fill="{a}" d="{D}"/>' + (f'<path fill="{b}" d="{BAR}"/>' if b else '') + '</g>'
def full(x, y, h, a, b):
    k = h / 216
    return f'<g transform="translate({x} {y}) scale({k:.5f})"><g transform="translate(-28 -20)"><path fill="{a}" d="{D}"/><path fill="{b}" d="{BAR}"/></g><g transform="translate(262 20)" fill-rule="evenodd"><path fill="{a}" d="{W1}"/><path fill="{b}" d="{W2}"/></g></g>'
def png(rel, base, body, w=256, h=256, size=None, fmt=None):
    dst = base / rel; dst.parent.mkdir(parents=True, exist_ok=True)
    cw, ch = size or (w, h)
    raw = subprocess.run(['rsvg-convert', '-w', str(cw), '-h', str(ch)], input=svg(w, h, body).encode(), capture_output=True, check=True).stdout
    if dst.suffix == '.png' and not fmt: dst.write_bytes(raw); return
    subprocess.run(['convert', 'png:-', *(fmt or ['-define', 'webp:lossless=true']), str(dst)], input=raw, check=True)
def dims(p): return tuple(map(int, subprocess.run(['identify', '-format', '%w %h', f'{p}[0]'], capture_output=True, text=True, check=True).stdout.split()))

# status badges, drawn at the lower right of a 256 square
def badge(kind, colour, cut):
    ring = f'<circle cx="190" cy="190" r="66" fill="{cut}"/>' if cut else ''
    s = f'fill="none" stroke="{colour}" stroke-width="24" stroke-linecap="square"'
    shape = {'check': f'<path {s} d="M158 194l22 22 44-48"/>', 'cross': f'<path {s} d="M166 166l48 48M214 166l-48 48"/>',
             'dots': ''.join(f'<circle cx="{x}" cy="196" r="14" fill="{colour}"/>' for x in (150, 190, 230)),
             'arrow': f'<path {s} d="M190 224v-62M160 186l30-30 30 30"/>'}[kind]
    return ring + shape
STATE = {'connected': ('check', '#0A8A6B', '#2BF0B8'), 'connecting': ('dots', '#0E1A40', '#FFFFFF'), 'disconnected': None,
         'error': ('cross', '#D81B60', '#FF6B9A'), 'needs-login': ('cross', '#D81B60', '#FF6B9A'),
         'update-connected': ('arrow', '#0A6FB8', '#4CC3FF'), 'update-disconnected': ('arrow', '#0A6FB8', '#4CC3FF')}
def tray(name):
    m = re.fullmatch(r'netbird-systemtray-(.+?)(-macos|-mono-dark|-mono|-dark)?\.png', name)
    state, kind = m[1], m[2] or ''
    s = STATE[state]
    if kind in ('-macos', '-mono', '-mono-dark'):
        c = WHITE if kind == '-mono-dark' else '#000000'
        # one colour: punch a gap so the badge stays readable
        hole = '<mask id="m"><rect width="256" height="256" fill="#fff"/><circle cx="190" cy="190" r="70" fill="#000"/></mask>' if s else ''
        body = f'{hole}<g{" mask=" + chr(34) + "url(#m)" + chr(34) if s else ""}>{mark(24, 20, 200, c)}</g>' + (badge(s[0], c, None) if s else '')
        # the menu bar and tray leave a margin around macOS art
        return f'<g transform="translate(38 38) scale(.703)">{body}</g>' if kind == '-macos' else body
    dark = kind == '-dark'
    tile = f'<rect x="8" y="8" width="240" height="240" rx="50" fill="{WHITE if dark else INK}"/>' + mark(50, 48, 156, INK if dark else WHITE, MINT)
    return tile + (badge(s[0], s[2 if dark else 1], INK if dark else WHITE) if s else '')

d = out / 'desktop'; shutil.rmtree(out, ignore_errors=True)
A = 'client/ui/assets/'
app = f'<rect width="256" height="256" rx="58" fill="{INK}"/>' + mark(43, 43, 170, WHITE, MINT)
for f in sorted((desk / A).glob('*.png')):
    n = f.name
    if 'menu-dot' in n: continue  # plain coloured dots
    png(A + n, d, tray(n) if 'systemtray' in n else app, size=dims(f))
mac = f'<rect x="100" y="100" width="824" height="824" rx="186" fill="{INK}"/>' + mark(242, 242, 540, WHITE, MINT)
png('client/ui/build/appicon.png', d, mac, 1024, 1024)
png('client/ui/build/banner.bmp', d, f'<rect width="164" height="314" fill="{INK}"/>' + mark(-34, 150, 232, '#1B2B5E') + full(19, 30, 29, WHITE, MINT), 164, 314, fmt=['-alpha', 'off', '-type', 'truecolor', '-compress', 'none', '-define', 'bmp:format=bmp3'])
def write(rel, base, text): p = base / rel; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(text)
icon = here / 'logo/Icons'
for a, b in (('tunnelD.ico', 'client/ui/build/windows/icon.ico'), ('tunnelD.icns', 'client/ui/build/darwin/icons.icns')):
    (d / b).parent.mkdir(parents=True, exist_ok=True); shutil.copy(icon / a, d / b)
L = 'client/ui/frontend/src/assets/logos/'
size = lambda w, h, s: s.replace('<svg ', f'<svg width="{w}" height="{h}" ', 1)
write(L + 'netbird.svg', d, size(23, 23, svg(23, 23, mark(0, .5, 22, '#7C8DB5', MINT))))
write(L + 'netbird-full.svg', d, size(100, 23, svg(100.3, 23, full(0, 0, 23, WHITE, MINT))))
write(L + 'netbird-full-light.svg', d, size(100, 23, svg(100.3, 23, full(0, 0, 23, INK, '#0A8A6B'))))
write('client/ui/build/appicon.icon/Assets/wails_icon_vector.svg', d, size(1024, 1024, svg(1024, 1024, mark(232, 232, 560, INK, MINT))))

# welcome pictures: where to find the icon on each system
def menu_picture(system):
    top = system == 'darwin'
    rows = ['Connected', 'Disconnect', None, 'default', None, 'Open tunnelD', 'Exit Node', None, 'Settings...', 'Help & Support', None, 'Quit tunnelD']
    g = ['<defs><linearGradient id="b" x2="0" y2="1"><stop stop-color="#12E0A8"/><stop offset="1" stop-color="#0A8567"/></linearGradient></defs>',
         '<rect width="584" height="502" fill="url(#b)"/>', f'<g opacity=".16">{mark(-90, 90, 470, INK)}</g>']
    x, y = (196, 60) if top else (180, 62)
    h = sum(9 if r is None else 38 for r in rows) + 16
    g.append(f'<rect x="{x}" y="{y}" width="330" height="{h}" rx="12" fill="#16213F" stroke="#31416F"/>')
    cy = y + 8
    for r in rows:
        if r is None: g.append(f'<path d="M{x + 14} {cy + 4.5}h302" stroke="#31416F"/>'); cy += 9; continue
        if r == 'Connected': g.append(f'<circle cx="{x + 24}" cy="{cy + 19}" r="7" fill="#2BF0B8"/>')
        if r in ('default', 'Exit Node', 'Help & Support'): g.append(f'<path d="M{x + 302} {cy + 13}l6 6-6 6" fill="none" stroke="#8FA0CC" stroke-width="2"/>')
        g.append(f'<text x="{x + 46}" y="{cy + 25.5}" font-family="Inter" font-size="18" fill="#fff">{r.replace("&", "&amp;")}</text>'); cy += 38
    by = 0 if top else 456
    g.append(f'<rect y="{by}" width="584" height="46" fill="{INK}"/>')
    ix = 214 if top else 212
    g.append(f'<rect x="{ix - 9}" y="{by + 5}" width="44" height="36" rx="8" fill="#31416F"/>' + mark(ix, by + 10, 26, WHITE, MINT))
    dots = {'darwin': (300, 346, 392), 'windows': (290, 334, 378), 'linux': (290, 334, 378)}[system]
    g += [f'<circle cx="{d}" cy="{by + 23}" r="8" fill="#8FA0CC" opacity=".7"/>' for d in dots]
    g.append(f'<text x="560" y="{by + 30}" text-anchor="end" font-family="Inter" font-size="17" fill="#fff">12:20</text>')
    return ''.join(g)
for system in ('darwin', 'linux', 'windows'):
    rel = f'client/ui/frontend/src/assets/img/tray-{system}.png'
    png(rel, d, menu_picture(system), 584, 502, dims(desk / rel))

a = out / 'android'; R = 'app/src/main/res/'
for f in sorted((andr / R).rglob('*')):
    rel = str(f.relative_to(andr)); n = f.name
    if n == 'ic_launcher_foreground.webp': png(rel, a, mark(29.5, 29.5, 49, WHITE, MINT), 108, 108, dims(f))
    elif n == 'ic_launcher.webp': png(rel, a, f'<rect x="12" y="12" width="232" height="232" rx="52" fill="{INK}"/>' + mark(54, 54, 148, WHITE, MINT), size=dims(f))
    elif n == 'ic_launcher_round.webp': png(rel, a, f'<circle cx="128" cy="128" r="118" fill="{INK}"/>' + mark(62, 58, 140, WHITE, MINT), size=dims(f))
    elif n == 'ic_banner.webp': png(rel, a, f'<rect width="320" height="180" fill="{INK}"/>' + full(38, 62, 56, WHITE, MINT), 320, 180, dims(f))
    elif n == 'nb_nav_logo.png': w, h = dims(f); png(rel, a, full(0, h * .15, h * .7, INK, '#0A8A6B'), w, h)
    elif n == 'ic_netbird_btn.png': png(rel, a, mark(0, 0, 42, '#0A8A6B'), 42, 42)
    elif n == 'ic_mask_bg.png': png(rel, a, f'<rect width="320" height="180" fill="{INK}"/>', 320, 180, dims(f))
    elif n == 'activation_on.png':
        night = 'night' in rel; png(rel, a, f'<circle cx="512" cy="512" r="430" fill="{MINT}" opacity=".14"/><circle cx="512" cy="512" r="350" fill="{INK if night else WHITE}" stroke="{MINT}" stroke-width="34"/>' + mark(342, 342, 340, WHITE if night else INK, MINT), 1024, 1024, dims(f))
def vec(w, h, vw, vh, groups):
    g = ''.join(f'\n    <group android:scaleX="{k:.5f}" android:scaleY="{k:.5f}" android:translateX="{x:.4f}" android:translateY="{y:.4f}">' + ''.join(f'\n        <path android:fillColor="{c}" android:fillType="evenOdd" android:pathData="{p}" />' for c, p in ps) + '\n    </group>' for k, x, y, ps in groups)
    return f'<?xml version="1.0" encoding="utf-8"?>\n<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="{w}dp"\n    android:height="{h}dp"\n    android:viewportWidth="{vw}"\n    android:viewportHeight="{vh}">{g}\n</vector>\n'
write(R + 'drawable/ic_netbird_tile.xml', a, vec(24, 24, 24, 24, [(20 / 216, 2.74 - 28 * 20 / 216, 2 - 20 * 20 / 216, [('#FFFFFF', D)])]))
k = 22.52 / 216; T = '@color/nb_txt'
write(R + 'drawable/nb_logo_full.xml', a, vec(98.2, 22.52, 98.2, 22.52, [(k, -28 * k, -20 * k, [(T, D), ('#12B98C', BAR)]), (k, 262 * k, 20 * k, [(T, W1), ('#12B98C', W2)])]))
for v in ('values', 'values-night'): write(f'{R}{v}/ic_launcher_background.xml', a, f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="ic_launcher_background">{INK}</color>\n</resources>\n')
print(sum(p.is_file() for p in out.rglob('*')), 'files')
