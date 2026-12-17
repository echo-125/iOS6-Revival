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



def player_glyph(name, px, color):
    s = px * 8
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if color == 'pink':
        col = (251, 114, 153, 255)
    elif color == 'gray':
        col = (190, 190, 190, 255)
    elif color == 'dark':
        col = (102, 102, 102, 255)
    else:
        col = (255, 255, 255, 255)
    w = max(2, int(s * 0.085))
    if name == 'play':
        d.polygon([(s*0.30, s*0.16), (s*0.30, s*0.84), (s*0.84, s*0.50)], fill=col)
    elif name == 'pause':
        d.rounded_rectangle([s*0.26, s*0.16, s*0.42, s*0.84], radius=int(s*0.03), fill=col)
        d.rounded_rectangle([s*0.58, s*0.16, s*0.74, s*0.84], radius=int(s*0.03), fill=col)
    elif name == 'back':
        d.line([(s*0.64, s*0.20), (s*0.34, s*0.50), (s*0.64, s*0.80)], fill=col, width=w, joint="curve")
    elif name == 'fullscreen':
        L, R, T, B, ln = int(s*0.20), int(s*0.80), int(s*0.20), int(s*0.80), int(s*0.30)
        d.line([(L,T),(L,T+ln)], fill=col, width=w); d.line([(L,T),(L+ln,T)], fill=col, width=w)
        d.line([(R,T),(R,T+ln)], fill=col, width=w); d.line([(R,T),(R-ln,T)], fill=col, width=w)
        d.line([(L,B),(L,B-ln)], fill=col, width=w); d.line([(L,B),(L+ln,B)], fill=col, width=w)
        d.line([(R,B),(R,B-ln)], fill=col, width=w); d.line([(R,B),(R-ln,B)], fill=col, width=w)
    elif name == 'fullscreen_exit':
        L, R, T, B, ln = int(s*0.32), int(s*0.68), int(s*0.32), int(s*0.68), int(s*0.22)
        d.line([(L,T),(L,T-ln)], fill=col, width=w); d.line([(L,T),(L-ln,T)], fill=col, width=w)
        d.line([(R,T),(R,T-ln)], fill=col, width=w); d.line([(R,T),(R+ln,T)], fill=col, width=w)
        d.line([(L,B),(L,B+ln)], fill=col, width=w); d.line([(L,B),(L-ln,B)], fill=col, width=w)
        d.line([(R,B),(R,B+ln)], fill=col, width=w); d.line([(R,B),(R+ln,B)], fill=col, width=w)
    elif name == 'replay':
        d.arc([s*0.22, s*0.22, s*0.78, s*0.78], start=40, end=330, fill=col, width=w)
        d.polygon([(s*0.70, s*0.08), (s*0.92, s*0.30), (s*0.60, s*0.34)], fill=col)
    elif name == 'check':
        d.line([(s*0.24, s*0.52), (s*0.44, s*0.72), (s*0.78, s*0.28)], fill=col, width=max(w, int(s*0.11)), joint="curve")
    elif name == 'placeholder':
        d.rounded_rectangle([s*0.16, s*0.22, s*0.84, s*0.78], radius=int(s*0.05), outline=col, width=max(2, int(s*0.05)))
        d.ellipse([s*0.30, s*0.33, s*0.42, s*0.45], fill=col)
        d.line([(s*0.26, s*0.70), (s*0.46, s*0.50), (s*0.62, s*0.66), (s*0.72, s*0.56), (s*0.80, s*0.66)], fill=col, width=max(2, int(s*0.045)), joint='curve')
    elif name == 'image_broken':
        d.rounded_rectangle([s*0.14, s*0.20, s*0.86, s*0.80], radius=int(s*0.05), outline=col, width=max(2, int(s*0.055)))
        d.ellipse([s*0.27, s*0.31, s*0.39, s*0.43], fill=col)
        d.line([(s*0.28, s*0.72), (s*0.50, s*0.48), (s*0.70, s*0.72)], fill=col, width=max(2, int(s*0.05)))
        d.line([(s*0.64, s*0.22), (s*0.50, s*0.50), (s*0.68, s*0.78)], fill=col, width=max(2, int(s*0.05)))
    return img.resize((px, px), Image.LANCZOS)


def generate_player_icons():
    names = ['play', 'pause', 'back', 'fullscreen', 'fullscreen_exit', 'replay', 'check', 'image_broken']
    for name in names:
        for color in ['white', 'pink']:
            player_glyph(name, 22, color).save(os.path.join(RES, 'player_%s_%s.png' % (name, color)))
            player_glyph(name, 44, color).save(os.path.join(RES, 'player_%s_%s@2x.png' % (name, color)))
    # v1.2.0: static placeholder (light gray) and dark broken glyph (visible on light gray).
    for name, color in [('placeholder', 'gray'), ('image_broken', 'dark')]:
        suffix = 'placeholder' if name == 'placeholder' else 'broken_dark'
        player_glyph(name, 22, color).save(os.path.join(RES, 'player_image_%s.png' % suffix))
        player_glyph(name, 44, color).save(os.path.join(RES, 'player_image_%s@2x.png' % suffix))


def generate_scrims():
    # 1 px wide vertical alpha gradients, stretched horizontally by the player bars.
    # Top scrim: opaque-ish black at the top fading to transparent at the bottom.
    for scale, name in [(1, 'player_scrim_top.png'), (2, 'player_scrim_top@2x.png')]:
        h = 44 * scale
        img = Image.new('RGBA', (scale, h), (0, 0, 0, 0))
        px = img.load()
        for y in range(h):
            t = y / float(h - 1)
            a = int(round(0.68 * (1.0 - t) * 255.0))
            for x in range(scale):
                px[x, y] = (0, 0, 0, a)
        img.save(os.path.join(RES, name))
    # Bottom scrim: transparent at the top fading to opaque-ish black at the bottom.
    for scale, name in [(1, 'player_scrim_bottom.png'), (2, 'player_scrim_bottom@2x.png')]:
        h = 44 * scale
        img = Image.new('RGBA', (scale, h), (0, 0, 0, 0))
        px = img.load()
        for y in range(h):
            t = y / float(h - 1)
            a = int(round(0.68 * t * 255.0))
            for x in range(scale):
                px[x, y] = (0, 0, 0, a)
        img.save(os.path.join(RES, name))


def generate_tab_selection():
    # Light tab-bar selection indicator: transparent with a 2 px pink bottom line.
    for scale, name in [(1, 'tab_selection.png'), (2, 'tab_selection@2x.png')]:
        w = scale
        h = 49 * scale
        line = 2 * scale
        img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        px = img.load()
        for y in range(h - line, h):
            for x in range(w):
                px[x, y] = (251, 114, 153, 255)
        img.save(os.path.join(RES, name))


def main():
    os.makedirs(RES, exist_ok=True)
    for name, size in [('Icon.png', 57), ('Icon@2x.png', 114), ('Icon-Small.png', 29), ('Icon-Small@2x.png', 58)]:
        app_icon(size).save(os.path.join(RES, name))
    for kind in ['home', 'search', 'dynamics', 'me']:
        tab_icon(kind, 30, kind).save(os.path.join(RES, 'tab_%s.png' % kind))
        tab_icon(kind, 60, kind).save(os.path.join(RES, 'tab_%s@2x.png' % kind))
    generate_player_icons()
    generate_scrims()
    generate_tab_selection()
    print('generated app icons, tab glyphs, player icons, scrims and tab selection in', RES)


if __name__ == '__main__':
    main()
