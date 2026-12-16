"""Generate PiliPlus-ios6 app icons and tab bar glyphs (all sizes @1x/@2x)."""
from PIL import Image, ImageDraw
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, 'Resources')


def app_icon(size):
    s = size * 4
    img = Image.new('RGBA', (s, s), '#FB7299')
    d = ImageDraw.Draw(img)
    # subtle top-to-bottom pink gradient
    for y in range(s):
        t = y / float(s - 1)
        c = (251 - int(16 * t), 114 + int(32 * t), 153 + int(22 * t), 255)
        d.line([(0, y), (s, y)], fill=c)
    # TV body
    m = int(s * 0.18)
    body = [m, int(s * 0.34), s - m, int(s * 0.84)]
    d.rounded_rectangle(body, radius=int(s * 0.07), outline='white', width=max(2, int(s * 0.045)))
    # antennas
    d.line([(int(s * 0.39), int(s * 0.35)), (int(s * 0.30), int(s * 0.18))], fill='white', width=max(2, int(s * 0.045)))
    d.line([(int(s * 0.61), int(s * 0.35)), (int(s * 0.70), int(s * 0.18))], fill='white', width=max(2, int(s * 0.045)))
    # eyes
    d.ellipse([int(s * 0.33), int(s * 0.50), int(s * 0.43), int(s * 0.67)], fill='white')
    d.ellipse([int(s * 0.57), int(s * 0.50), int(s * 0.67), int(s * 0.67)], fill='white')
    # tiny blue play triangle accent
    d.polygon([(int(s * 0.47), int(s * 0.72)), (int(s * 0.47), int(s * 0.80)), (int(s * 0.56), int(s * 0.76))], fill='#00A1D6')
    return img.resize((size, size), Image.LANCZOS)


def tab_icon(name, size, kind):
    s = size * 8
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    col = (54, 54, 54, 255)
    w = max(2, int(s * 0.075))
    pad = int(s * 0.17)
    if kind == 'home':
        d.line([(s * 0.5, pad), (pad, s * 0.48), (s - pad, s * 0.48)], fill=col, width=w, joint='curve')
        d.rounded_rectangle([s * 0.24, s * 0.44, s * 0.76, s * 0.84], radius=int(s * 0.03), outline=col, width=w)
        d.rectangle([s * 0.44, s * 0.62, s * 0.56, s * 0.84], fill=col)
    elif kind == 'search':
        d.ellipse([pad, pad, s * 0.66, s * 0.66], outline=col, width=w)
        d.line([(s * 0.61, s * 0.61), (s - pad, s - pad)], fill=col, width=w)
    elif kind == 'dynamics':
        d.rounded_rectangle([pad, pad * 1.2, s - pad, s * 0.66], radius=int(s * 0.12), outline=col, width=w)
        d.polygon([(s * 0.28, s * 0.66), (s * 0.28, s * 0.85), (s * 0.47, s * 0.66)], fill=col)
        d.ellipse([s * 0.32, s * 0.37, s * 0.39, s * 0.44], fill=col)
        d.ellipse([s * 0.46, s * 0.37, s * 0.53, s * 0.44], fill=col)
        d.ellipse([s * 0.60, s * 0.37, s * 0.67, s * 0.44], fill=col)
    else:  # me
        d.ellipse([s * 0.34, pad, s * 0.66, s * 0.46], outline=col, width=w)
        d.arc([s * 0.16, s * 0.48, s * 0.84, s * 1.10], 180, 360, fill=col, width=w)
    return img.resize((size, size), Image.LANCZOS)


def main():
    os.makedirs(RES, exist_ok=True)
    for name, size in [('Icon.png', 57), ('Icon@2x.png', 114), ('Icon-Small.png', 29), ('Icon-Small@2x.png', 58)]:
        app_icon(size).save(os.path.join(RES, name))
    for kind in ['home', 'search', 'dynamics', 'me']:
        tab_icon(kind, 30, kind).save(os.path.join(RES, 'tab_%s.png' % kind))
        tab_icon(kind, 60, kind).save(os.path.join(RES, 'tab_%s@2x.png' % kind))
    print('generated app icons and 4 tab glyph pairs in', RES)


if __name__ == '__main__':
    main()
