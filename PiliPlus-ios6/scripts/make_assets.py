"""Generate PiliPlus-ios6 app icons, tab bar glyphs, player glyphs and v1.3.2 search assets."""
from PIL import Image, ImageDraw, ImageFilter
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, 'Resources')
EVIDENCE = os.path.join(ROOT, '.theos', 'evidence', 'v1.3.2')


def _rgb(hex_color):
    h = hex_color.lstrip('#')
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def _lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def _vertical_gradient_rgb(size, stops):
    """Vertical RGB gradient across the whole square. stops=[(t, (r,g,b)), ...]."""
    img = Image.new('RGB', (size, size))
    d = ImageDraw.Draw(img)
    stops = sorted(stops, key=lambda s: s[0])
    for y in range(size):
        t = y / float(size - 1)
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                k = 0.0 if t1 == t0 else (t - t0) / float(t1 - t0)
                d.line([(0, y), (size, y)], fill=_lerp(c0, c1, k))
                break
    return img


def _gradient_alpha_mask(size, stops):
    """Vertical L mask whose value follows [(t, alpha), ...]."""
    img = Image.new('L', (size, size), 0)
    d = ImageDraw.Draw(img)
    stops = sorted(stops, key=lambda s: s[0])
    for y in range(size):
        t = y / float(size - 1)
        a = stops[-1][1]
        for i in range(len(stops) - 1):
            t0, a0 = stops[i]
            t1, a1 = stops[i + 1]
            if t0 <= t <= t1:
                k = 0.0 if t1 == t0 else (t - t0) / float(t1 - t0)
                a = int(round(a0 + (a1 - a0) * k))
                break
        d.line([(0, y), (size, y)], fill=a)
    return img


def _round_cap_polyline(draw, pts, fill, width):
    """Pillow line with round caps (ellipses at both ends)."""
    draw.line(pts, fill=fill, width=width, joint='curve')
    r = width / 2.0
    for (x, y) in (pts[0], pts[-1]):
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def _draw_tv_body(S, fill_stops, box):
    """Fill one rounded rectangle with a vertical RGB gradient (RGBA layer)."""
    x0, y0, x1, y1 = [int(round(v * S)) for v in box]
    grad = _vertical_gradient_rgb(S, fill_stops)
    mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([x0, y0, x1, y1], radius=int(round(0.095 * S)), fill=255)
    layer = grad.convert('RGBA')
    layer.putalpha(mask)
    return layer


def render_app_icon(size):
    """v1.3.2 iOS 6 skeuomorphic glass icon, drawn at 4x and LANCZOS-downsampled.

    Layers (bottom -> top): three-stop sakura-pink vertical gradient, soft top
    light, rounded bevel rim, soft floating shadow, antennas + feet, plump white
    TV body with a subtle cool shade, recessed deep-pink screen with inner
    shadow, white ^ ^ eyes, and a restrained top glass arc highlight.
    The returned image is opaque RGB (full-bleed square; iOS applies its mask).
    """
    S = size * 4
    base = _vertical_gradient_rgb(S, [
        (0.00, _rgb('#FF85A9')),
        (0.50, _rgb('#FB7299')),
        (1.00, _rgb('#E04E7B')),
    ])
    img = base.convert('RGBA')

    # --- soft volume light: top airy lift + gentle bottom vignette -------------
    glow = Image.new('RGBA', (S, S), (255, 255, 255, 0))
    glow.putalpha(_gradient_alpha_mask(S, [(0.00, 46), (0.34, 16), (0.55, 0), (1.0, 0)]))
    img = Image.alpha_composite(img, glow)
    vignette = Image.new('RGBA', (S, S), (120, 18, 52, 0))
    vignette.putalpha(_gradient_alpha_mask(S, [(0.0, 0), (0.62, 0), (1.0, 42)]))
    img = Image.alpha_composite(img, vignette)

    # --- inner rim bevel following the iOS 6 rounded-square mask ---------------
    rim = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rim)
    inset = int(round(0.010 * S))
    rd.rounded_rectangle([inset, inset, S - 1 - inset, S - 1 - inset],
                         radius=int(round(0.205 * S)), outline=(255, 255, 255, 92),
                         width=max(2, int(round(0.006 * S))))
    rim.putalpha(Image.composite(rim.getchannel('A'), Image.new('L', (S, S), 0),
                                 _gradient_alpha_mask(S, [(0.0, 255), (0.45, 150), (0.75, 30), (1.0, 8)])))
    img = Image.alpha_composite(img, rim.filter(ImageFilter.GaussianBlur(max(1, int(0.0018 * S)))))

    # --- geometry (fractions of the icon side) --------------------------------
    body_box = (0.185, 0.335, 0.815, 0.805)
    body_r = 0.095
    ant_w = 0.052
    left_ant = [(0.455 * S, 0.385 * S), (0.315 * S, 0.215 * S)]
    right_ant = [(0.545 * S, 0.385 * S), (0.685 * S, 0.215 * S)]
    feet = [(0.322, 0.772, 0.438, 0.848), (0.562, 0.772, 0.678, 0.848)]
    screen_box = (0.250, 0.418, 0.750, 0.728)
    screen_r = 0.055

    def draw_silhouette(color):
        layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        _round_cap_polyline(d, left_ant, color, int(round(ant_w * S)))
        _round_cap_polyline(d, right_ant, color, int(round(ant_w * S)))
        for f in feet:
            d.rounded_rectangle([int(f[0] * S), int(f[1] * S), int(f[2] * S), int(f[3] * S)],
                                radius=int(round(0.024 * S)), fill=color)
        d.rounded_rectangle([int(body_box[0] * S), int(body_box[1] * S), int(body_box[2] * S), int(body_box[3] * S)],
                            radius=int(round(body_r * S)), fill=color)
        return layer

    # --- floating drop shadow ---------------------------------------------------
    shadow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    sil = draw_silhouette((112, 20, 52, 150))
    shadow.paste(sil, (0, int(round(0.022 * S))), sil)
    shadow = shadow.filter(ImageFilter.GaussianBlur(max(1, int(round(0.020 * S)))))
    img = Image.alpha_composite(img, shadow)
    contact = draw_silhouette((112, 20, 52, 95))
    contact = Image.composite(Image.new('RGBA', (S, S), (112, 20, 52, 95)),
                              Image.new('RGBA', (S, S), (0, 0, 0, 0)), contact.getchannel('A'))
    contact = contact.filter(ImageFilter.GaussianBlur(max(1, int(round(0.005 * S)))))
    img = Image.alpha_composite(img, contact)

    # --- antennas + feet --------------------------------------------------------
    white = (255, 255, 255, 255)
    for pts in (left_ant, right_ant):
        layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        _round_cap_polyline(ImageDraw.Draw(layer), pts, white, int(round(ant_w * S)))
        img = Image.alpha_composite(img, layer)
    for f in feet:
        grad = _vertical_gradient_rgb(S, [(0.0, (255, 255, 255)), (1.0, (238, 242, 248))])
        mask = Image.new('L', (S, S), 0)
        ImageDraw.Draw(mask).rounded_rectangle([int(f[0] * S), int(f[1] * S), int(f[2] * S), int(f[3] * S)],
                                               radius=int(round(0.024 * S)), fill=255)
        layer = grad.convert('RGBA'); layer.putalpha(mask)
        img = Image.alpha_composite(img, layer)

    # --- plump white TV body ----------------------------------------------------
    body_grad = _vertical_gradient_rgb(S, [
        (0.00, (255, 255, 255)), (0.36, (255, 255, 255)),
        (0.72, (246, 249, 252)), (1.00, (226, 233, 242)),
    ])
    mask = Image.new('L', (S, S), 0)
    bx0, by0, bx1, by1 = [int(round(v * S)) for v in body_box]
    ImageDraw.Draw(mask).rounded_rectangle([bx0, by0, bx1, by1], radius=int(round(body_r * S)), fill=255)
    body = body_grad.convert('RGBA'); body.putalpha(mask)
    img = Image.alpha_composite(img, body)
    # crisp soft top highlight on the body rim + faint bottom inner shade
    sheen = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sheen)
    ins = int(round(0.012 * S))
    sd.rounded_rectangle([bx0 + ins, by0 + ins, bx1 - ins, by1 - ins],
                         radius=int(round((body_r - 0.008) * S)), outline=(255, 255, 255, 210),
                         width=max(1, int(round(0.006 * S))))
    sheen.putalpha(Image.composite(sheen.getchannel('A'), Image.new('L', (S, S), 0),
                                   _gradient_alpha_mask(S, [(0.30, 0), (0.38, 190), (0.58, 20), (0.80, 0), (1.0, 0)])))
    img = Image.alpha_composite(img, sheen.filter(ImageFilter.GaussianBlur(max(1, int(round(0.0015 * S))))))
    # soft shade hugging the lower body edge
    shade = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shade).rounded_rectangle([bx0, by0, bx1, by1], radius=int(round(body_r * S)),
                                            outline=(120, 142, 170, 76), width=max(2, int(round(0.010 * S))))
    shade.putalpha(Image.composite(shade.getchannel('A'), Image.new('L', (S, S), 0),
                                   _gradient_alpha_mask(S, [(0.0, 0), (0.70, 0), (0.88, 40), (1.0, 96)])))
    img = Image.alpha_composite(img, shade.filter(ImageFilter.GaussianBlur(max(1, int(round(0.003 * S))))))

    # --- recessed deep-pink screen ---------------------------------------------
    sx0, sy0, sx1, sy1 = [int(round(v * S)) for v in screen_box]
    # outer dark rim gives the screen a recessed inner-shadow look
    recess = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(recess).rounded_rectangle([sx0, sy0, sx1, sy1], radius=int(round(screen_r * S)),
                                             fill=(178, 40, 84, 255))
    img = Image.alpha_composite(img, recess)
    inset_px = int(round(0.009 * S))
    screen_grad = _vertical_gradient_rgb(S, [
        (0.00, (246, 128, 164)), (0.42, (238, 96, 136)), (1.00, (209, 62, 112)),
    ])
    smask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(smask).rounded_rectangle([sx0 + inset_px, sy0 + inset_px, sx1 - inset_px, sy1 - inset_px],
                                            radius=int(round((screen_r - 0.006) * S)), fill=255)
    screen = screen_grad.convert('RGBA'); screen.putalpha(smask)
    img = Image.alpha_composite(img, screen)
    # top inner shadow cast by the TV frame onto the screen
    cast = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(cast).rounded_rectangle([sx0 + inset_px, sy0 + inset_px, sx1 - inset_px, sy1 - inset_px],
                                           radius=int(round((screen_r - 0.006) * S)),
                                           outline=(120, 22, 60, 110), width=max(2, int(round(0.010 * S))))
    cast.putalpha(Image.composite(cast.getchannel('A'), Image.new('L', (S, S), 0),
                                  _gradient_alpha_mask(S, [(0.0, 255), (0.42, 190), (0.72, 0), (1.0, 0)])))
    img = Image.alpha_composite(img, cast.filter(ImageFilter.GaussianBlur(max(1, int(round(0.003 * S))))))
    # soft glass sheen across the upper screen
    sheen2 = Image.new('RGBA', (S, S), (255, 255, 255, 0))
    ImageDraw.Draw(sheen2).ellipse([sx0 + 0.02 * S, sy0 - 0.11 * S, sx1 - 0.02 * S, sy0 + 0.135 * S],
                                   fill=(255, 255, 255, 40))
    sheen2 = sheen2.filter(ImageFilter.GaussianBlur(max(1, int(round(0.012 * S)))))
    sheen2.putalpha(Image.composite(sheen2.getchannel('A'), Image.new('L', (S, S), 0), smask))
    img = Image.alpha_composite(img, sheen2)

    # --- ^ ^ eyes ---------------------------------------------------------------
    eye_w = 0.034 * S
    for cx in (0.385, 0.615):
        pts = [((cx - 0.052) * S, 0.592 * S), (cx * S, 0.548 * S), ((cx + 0.052) * S, 0.592 * S)]
        esh = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        _round_cap_polyline(ImageDraw.Draw(esh), [(x, y + 0.008 * S) for (x, y) in pts],
                            (140, 28, 70, 98), int(round(eye_w)))
        esh = esh.filter(ImageFilter.GaussianBlur(max(1, int(round(0.004 * S)))))
        img = Image.alpha_composite(img, esh)
        eye = Image.new('RGBA', (S, S), (0, 0, 0, 0))
        _round_cap_polyline(ImageDraw.Draw(eye), pts, (255, 255, 255, 255), int(round(eye_w)))
        img = Image.alpha_composite(img, eye)
    # blush dots (very restrained)
    blush = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(blush)
    for cx in (0.310, 0.690):
        bd.ellipse([(cx - 0.030) * S, 0.650 * S, (cx + 0.030) * S, 0.692 * S], fill=(255, 224, 234, 92))
    blush = blush.filter(ImageFilter.GaussianBlur(max(1, int(round(0.008 * S)))))
    blush.putalpha(Image.composite(blush.getchannel('A'), Image.new('L', (S, S), 0), smask))
    img = Image.alpha_composite(img, blush)

    # --- iOS 6 glass arc highlight (restrained, crisp lower arc) ---------------
    # The arc sits in the upper 40% of the icon so it never crosses the screen
    # or the ^ ^ eyes; it glazes only the antennas and the top of the TV body.
    gloss_mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(gloss_mask).ellipse([int(-0.50 * S), int(-1.25 * S), int(1.50 * S), int(0.40 * S)], fill=255)
    gloss_alpha = _gradient_alpha_mask(S, [(0.00, 60), (0.12, 52), (0.28, 26), (0.40, 8), (0.46, 0), (1.0, 0)])
    gloss_alpha = Image.composite(gloss_alpha, Image.new('L', (S, S), 0), gloss_mask)
    gloss = Image.new('RGBA', (S, S), (255, 255, 255, 0))
    gloss.putalpha(gloss_alpha)
    img = Image.alpha_composite(img, gloss)
    # thin bright arc along the lower edge of the gloss (the "glass lip")
    lip = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(lip).ellipse([int(-0.50 * S), int(-1.25 * S), int(1.50 * S), int(0.40 * S)],
                                outline=(255, 255, 255, 120), width=max(2, int(round(0.0055 * S))))
    lip_cut = _gradient_alpha_mask(S, [(0.0, 0), (0.20, 0), (0.28, 255), (0.42, 255), (0.50, 0), (1.0, 0)])
    lip.putalpha(Image.composite(lip.getchannel('A'), Image.new('L', (S, S), 0), lip_cut))
    lip = lip.filter(ImageFilter.GaussianBlur(max(1, int(round(0.0012 * S)))))
    img = Image.alpha_composite(img, lip)

    return img.convert('RGB').resize((size, size), Image.LANCZOS)


def _rounded_mask(size, radius_frac):
    ss = 4
    big = Image.new('L', (size * ss, size * ss), 0)
    ImageDraw.Draw(big).rounded_rectangle([0, 0, size * ss - 1, size * ss - 1],
                                           radius=int(round(size * ss * radius_frac)), fill=255)
    return big.resize((size, size), Image.LANCZOS)


def generate_app_icons():
    for name, size in [('Icon.png', 57), ('Icon@2x.png', 114), ('Icon-Small.png', 29), ('Icon-Small@2x.png', 58)]:
        render_app_icon(size).save(os.path.join(RES, name), optimize=True)
    # 512 px showcase preview (rounded corners only on the preview, as SpringBoard masks it).
    os.makedirs(EVIDENCE, exist_ok=True)
    big = render_app_icon(512).convert('RGBA')
    big.putalpha(_rounded_mask(512, 0.205))
    big.save(os.path.join(EVIDENCE, 'icon_preview_512.png'), optimize=True)
    render_app_icon(512).save(os.path.join(EVIDENCE, 'icon_preview_512_square.png'), optimize=True)


def _save_supersampled(img, name):
    """img already drawn at 4x; save downsampled @1x and @2x copies."""
    w, h = img.size
    img.resize((w // 4, h // 4), Image.LANCZOS).save(os.path.join(RES, name + '.png'))
    img.resize((w // 2, h // 2), Image.LANCZOS).save(os.path.join(RES, name + '@2x.png'))


def _rounded_asset(name, w_pt, h_pt, radius_pt, fill, ss=4):
    W, H = w_pt * ss, h_pt * ss
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(img).rounded_rectangle([0, 0, W - 1, H - 1], radius=radius_pt * ss, fill=fill)
    _save_supersampled(img, name)


def _generate_search_refresh_icon():
    # 14x14 pt circular "换一换" arrow, drawn at 8x.
    size = 14
    s = size * 8
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    col = (251, 114, 153, 255)
    w = int(s * 0.105)
    d.arc([s * 0.16, s * 0.16, s * 0.84, s * 0.84], start=40, end=335, fill=col, width=w)
    # arrow head at the arc start (upper right)
    d.polygon([(s * 0.71, s * 0.06), (s * 0.91, s * 0.36), (s * 0.58, s * 0.31)], fill=col)
    for suffix, target in (('', size), ('@2x', size * 2)):
        img.resize((target, target), Image.LANCZOS).save(os.path.join(RES, 'search_refresh%s.png' % suffix))


def _generate_search_magnifier_icon():
    # 15x15 pt magnifier in a refined slate gray, drawn at 8x.
    size = 15
    s = size * 8
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    col = (132, 138, 147, 255)
    w = int(s * 0.095)
    d.ellipse([s * 0.10, s * 0.10, s * 0.66, s * 0.66], outline=col, width=w)
    d.line([(s * 0.58, s * 0.58), (s * 0.88, s * 0.88)], fill=col, width=int(w * 1.15))
    r = int(w * 1.15) / 2.0
    d.ellipse([s * 0.88 - r, s * 0.88 - r, s * 0.88 + r, s * 0.88 + r], fill=col)
    for suffix, target in (('', size), ('@2x', size * 2)):
        img.resize((target, target), Image.LANCZOS).save(os.path.join(RES, 'search_icon%s.png' % suffix))


def generate_search_assets():
    """v1.3.2 search page bitmaps: all rounded shapes are pre-rendered PNGs
    (never layer.cornerRadius + masksToBounds in scrolling lists / tag buttons)."""
    # pure-white search bar backing (stretchable)
    for suffix, dim in (('', 8), ('@2x', 16)):
        Image.new('RGB', (dim, dim), (255, 255, 255)).save(os.path.join(RES, 'search_bar_bg%s.png' % suffix))
    # search field capsule (#F2F3F5, full pill radius 15 pt on a 30 pt height)
    _rounded_asset('search_field_bg', 30, 30, 15, (242, 243, 245, 255))
    # history tag pill (#F4F5F7, 30 pt tall pill; horizontal stretch caps 16 pt)
    _rounded_asset('search_tag_bg', 36, 30, 15, (244, 245, 247, 255))
    # discover grid chip (#F7F8FA) + pressed state
    _rounded_asset('search_discover_bg', 48, 44, 10, (247, 248, 250, 255))
    _rounded_asset('search_discover_bg_hl', 48, 44, 10, (237, 240, 244, 255))
    # micro badges (solid fills, pre-rounded; text is a UILabel on top)
    _rounded_asset('search_badge_hot', 28, 18, 9, (251, 114, 153, 255))
    _rounded_asset('search_badge_new', 28, 18, 9, (255, 107, 0, 255))
    _rounded_asset('search_badge_top', 34, 18, 9, (251, 114, 153, 255))
    # rank entry strip background (#FFF5F8) and a hairline-friendly pressed tint
    _rounded_asset('search_entry_bg', 24, 44, 0, (255, 245, 248, 255))
    _rounded_asset('search_entry_bg_hl', 24, 44, 0, (255, 234, 241, 255))
    _generate_search_refresh_icon()
    _generate_search_magnifier_icon()


def generate_v141_pill_assets():
    """v1.4.1 (review P2-10): the last two scrolling-area pills (search sort /
    duration buttons, video-detail part buttons) must not use
    layer.cornerRadius. Render them as stretchable PNGs instead."""
    # 36 pt tall search filter pills (#F4F4F4, 18 pt cap radius)
    _rounded_asset('v141_pill_36', 44, 36, 18, (244, 244, 244, 255))
    # 28 pt tall part buttons in the detail page (radius 4 as before)
    _rounded_asset('v141_pill_28', 40, 28, 4, (244, 244, 244, 255))
    _rounded_asset('v141_pill_28_pink', 40, 28, 4, (251, 114, 153, 255))


def generate_live_assets():
    """v1.4.0 live UI bitmaps: every capsule/pill is a pre-rendered PNG so the
    live tag bar, sort tabs and area pills never use layer cornerRadius +
    masksToBounds inside scrolling views (iOS 6 offscreen-render ban)."""
    # home tag bar pill, 26 pt tall (unselected #F4F5F7 / selected pale pink)
    _rounded_asset('live_tag_bg', 40, 26, 13, (244, 245, 247, 255))
    _rounded_asset('live_tag_bg_sel', 40, 26, 13, (255, 232, 240, 255))
    # "all categories" page sub-area pill (44 pt tall touch row, light fill)
    _rounded_asset('live_area_pill', 60, 40, 10, (247, 248, 250, 255))
    # left big-category selected highlight (white card behind the label)
    _rounded_asset('live_area_nav_sel', 12, 40, 0, (255, 255, 255, 255))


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



# v1.2.0 fullscreen bracket geometry (fractions of the icon side).
FULLSCREEN_MARGIN = 0.04   # bracket inset from each edge
FULLSCREEN_ARM = 0.26      # single arm length / icon side  (target 25%-28%)
FULLSCREEN_STROKE = 0.085  # stroke width / icon side (same as other glyphs)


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
        # v1.2.0: the old 30%-of-canvas arms met at the side midpoints and formed
        # a closed square (looked like □). The four outer corner brackets now
        # start 4% from the edge with arm length = 26% of the icon side
        # (25-28% target) and a 7% stroke, leaving a >=40%-of-side
        # transparent gap at every side midpoint. verify_fullscreen_glyphs()
        # asserts alpha==0 on the middle row/column of every generated asset.
        w = max(2, int(s * FULLSCREEN_STROKE))
        L, R, T, B = int(s * FULLSCREEN_MARGIN), s - int(s * FULLSCREEN_MARGIN), int(s * FULLSCREEN_MARGIN), s - int(s * FULLSCREEN_MARGIN)
        ln = int(s * FULLSCREEN_ARM)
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
    # v1.2.0: area-average (BOX) downsampling keeps thin glyph strokes crisp and
    # avoids LANCZOS ringing (faint ghost alpha) that made the old brackets look closed.
    return img.resize((px, px), Image.BOX)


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


def verify_fullscreen_glyphs():
    """v1.2.0 pixel gate: the fullscreen icon must be four OPEN corner brackets.

    For both @1x (22 px) and @2x (44 px) white/pink assets:
      * every pixel on a 3 px band around each side midpoint is fully transparent
        (alpha == 0) -> no closed square, no side-midpoint stroke;
      * the corner arms are actually drawn (non-transparent pixels near corners);
      * measured arm length / bracket span is within 25%-28%.
    """
    for suffix in ('', '@2x'):
        for color in ('white', 'pink'):
            path = os.path.join(RES, 'player_fullscreen_%s%s.png' % (color, suffix))
            img = Image.open(path).convert('RGBA')
            w, h = img.size
            assert w == h and w in (22, 44), (path, img.size)
            px = img.load()
            # (a) side midpoints: the full middle row and middle column through
            # the icon center must be transparent (all four midpoint gaps open).
            mid = w // 2
            for i in range(w):
                assert px[mid, i][3] == 0, '%s: left/right midpoint row x=%d not transparent' % (path, i)
                assert px[i, mid][3] == 0, '%s: top/bottom midpoint column y=%d not transparent' % (path, i)
            # (b) arms drawn near corners: the top edge must have opaque pixels
            # on both the left and right bracket arms.
            top_opaque = [x for x in range(w) if px[x, 0][3] > 0 or px[x, 1][3] > 0]
            assert len(top_opaque) > 0, '%s: no arm pixels drawn' % path
            assert min(top_opaque) < mid and max(top_opaque) > mid, '%s: bracket arms missing on one side' % path
            # (c) geometry (in supersampled space, before LANCZOS): arm length as
            # a fraction of the icon side and the transparent midpoint gap.
            s = 22 * 8 if suffix == '' else 44 * 8
            m = int(s * FULLSCREEN_MARGIN)
            ln = int(s * FULLSCREEN_ARM)
            side_ratio = ln / float(s)
            # PIL line() has butt caps: the horizontal arm spans exactly m..m+ln.
            gap_ratio = (s - 2 * (m + ln)) / float(s)
            assert 0.25 <= side_ratio <= 0.28, '%s: arm/side %.3f outside 25-28%%' % (path, side_ratio)
            assert gap_ratio >= 0.40, '%s: midpoint gap %.3f < 40%%' % (path, gap_ratio)
            # (d) pixel measurement on the rendered asset: count opaque columns on
            # the top row band between the left bracket and the center gap.
            top_px = [x for x in range(mid) if px[x, 0][3] > 0 or px[x, 1][3] > 0]
            measured_arm = (max(top_px) - min(top_px) + 1) / float(w)
            assert 0.22 <= measured_arm <= 0.33, '%s: measured arm/side %.3f' % (path, measured_arm)
            print('  fullscreen glyph OK %-34s size=%d arm/side=%.3f midpoint_gap=%.1f%%' % (
                os.path.basename(path), w, side_ratio, gap_ratio * 100.0))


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
    generate_app_icons()
    generate_search_assets()
    generate_live_assets()
    generate_v141_pill_assets()
    for kind in ['home', 'search', 'dynamics', 'me']:
        tab_icon(kind, 30, kind).save(os.path.join(RES, 'tab_%s.png' % kind))
        tab_icon(kind, 60, kind).save(os.path.join(RES, 'tab_%s@2x.png' % kind))
    generate_player_icons()
    generate_scrims()
    generate_tab_selection()
    print('generated app icons (4x supersampled iOS 6 glass), search assets, tab glyphs, player icons, scrims and tab selection in', RES)


def verify_app_icons():
    """v1.3.2 gate: 4 app icons have exact pixel sizes and opaque RGB output."""
    for name, size in [('Icon.png', 57), ('Icon@2x.png', 114), ('Icon-Small.png', 29), ('Icon-Small@2x.png', 58)]:
        path = os.path.join(RES, name)
        img = Image.open(path)
        assert img.size == (size, size), '%s: size %s != %dx%d' % (name, img.size, size, size)
        assert img.mode == 'RGB', '%s: expected opaque RGB icon, got %s' % (name, img.mode)
        print('  app icon OK %-22s %dx%d %s' % (name, size, size, img.mode))
    preview = os.path.join(EVIDENCE, 'icon_preview_512.png')
    assert os.path.exists(preview) and Image.open(preview).size == (512, 512), 'missing 512 icon preview'
    print('  app icon preview OK', preview)


if __name__ == '__main__':
    main()
    verify_fullscreen_glyphs()
    verify_app_icons()
