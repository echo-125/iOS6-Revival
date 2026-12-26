#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Generate crisp retro-aviation cartography assets for RetroRadio v1.2.1 full-canvas WaveMap.

Outputs into RetroRadio-ios6/Resources/:
  - map_china_base@2x.png  (640x642 px, 3x supersampled from 1920x1926 via LANCZOS)
  - map_china.json         (34 provinces, 7 regions, tightened rings, precomputed zoom)
  - map_world_base@2x.png  (640x642 px, 3x supersampled from 1920x1926 via LANCZOS)
  - map_world.json         (6 continents, 23 countries, bgRings, tightened rings, precomputed zoom)

Read-only inputs:
  - WaveAtlas/scripts/china_provinces.json
  - TuningLab/tmp/countries-110m.json
  - RetroRadio-ios6/Resources/catalog_cn.json
  - RetroRadio-ios6/Resources/world_stations.json

Hard geometric gates (exits non-zero on ANY failure):
  - China N-S: 黑龙江.y < 北京.y < 上海.y < 广东.y < 海南.y
  - China E-W: 新疆.x < 四川.x < 湖北.x < 上海.x < 黑龙江.x
  - World N-S: 英国.y < 日本.y < 巴西.y < 澳大利亚.y
  - World E-W: 美国.x < 英国.x < 德国.x < 中国.x < 日本.x
  - Europe spatial spread: 英国.x < 德国.x, 法国.x < 意大利.x, X span >= 90 pt, zero overlap
  - All region/continent labels & zoomed province/country labels strictly non-overlapping
"""
import json
import math
import os
import sys
from collections import defaultdict

from PIL import Image, ImageDraw

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
RR_ROOT = os.path.dirname(SCRIPT_DIR)
WS_ROOT = os.path.dirname(RR_ROOT)

CN_GEO_SRC = os.path.join(WS_ROOT, "WaveAtlas", "scripts", "china_provinces.json")
WORLD_TOPO_SRC = os.path.join(WS_ROOT, "TuningLab", "tmp", "countries-110m.json")
CN_STATIONS_SRC = os.path.join(RR_ROOT, "Resources", "catalog_cn.json")
WORLD_STATIONS_SRC = os.path.join(RR_ROOT, "Resources", "world_stations.json")
RES_DIR = os.path.join(RR_ROOT, "Resources")

MAP_W = 320.0
MAP_H = 321.0
FINAL_SCALE = 2         # @2x => 640x642 px
SUPERSAMPLE = 3         # 3x supersampling => 1920x1926 px drawing canvas
DRAW_SCALE = FINAL_SCALE * SUPERSAMPLE  # 6x logical pt
FW = int(MAP_W * FINAL_SCALE)
FH = int(MAP_H * FINAL_SCALE)
DW = int(MAP_W * DRAW_SCALE)
DH = int(MAP_H * DRAW_SCALE)

# South China Sea inset (logical pt, sits cleanly above 34pt minimized sheet bar y=287)
SCS_BOX = (262.0, 212.0, 48.0, 62.0)

PROV_SHORT = {
    "北京市": "北京", "天津市": "天津", "河北省": "河北", "山西省": "山西", "内蒙古自治区": "内蒙古",
    "辽宁省": "辽宁", "吉林省": "吉林", "黑龙江省": "黑龙江",
    "上海市": "上海", "江苏省": "江苏", "浙江省": "浙江", "安徽省": "安徽",
    "福建省": "福建", "江西省": "江西", "山东省": "山东", "台湾省": "台湾",
    "河南省": "河南", "湖北省": "湖北", "湖南省": "湖南",
    "广东省": "广东", "广西壮族自治区": "广西", "海南省": "海南", "香港特别行政区": "香港", "澳门特别行政区": "澳门",
    "重庆市": "重庆", "四川省": "四川", "贵州省": "贵州", "云南省": "云南", "西藏自治区": "西藏",
    "陕西省": "陕西", "甘肃省": "甘肃", "青海省": "青海", "宁夏回族自治区": "宁夏", "新疆维吾尔自治区": "新疆",
}

CN_REGIONS = [
    ("华北", ["北京", "天津", "河北", "山西", "内蒙古"], (54, 80, 106)),
    ("东北", ["辽宁", "吉林", "黑龙江"], (41, 66, 92)),
    ("华东", ["上海", "江苏", "浙江", "安徽", "福建", "江西", "山东", "台湾"], (44, 92, 112)),
    ("华中", ["河南", "湖北", "湖南"], (64, 78, 104)),
    ("华南", ["广东", "广西", "海南", "香港", "澳门"], (42, 100, 100)),
    ("西南", ["重庆", "四川", "贵州", "云南", "西藏"], (56, 70, 96)),
    ("西北", ["陕西", "甘肃", "青海", "宁夏", "新疆"], (40, 74, 100)),
]

PROV_TO_REGION = {}
CN_REGION_COLOR = {}
for rn, plist, col in CN_REGIONS:
    CN_REGION_COLOR[rn] = col
    for p in plist:
        PROV_TO_REGION[p] = rn

WORLD_CONTINENTS = [
    ("北美", ["US", "CA", "MX"], (48, 82, 106)),
    ("拉美", ["BR", "AR", "CO"], (42, 96, 94)),
    ("欧洲", ["GB", "DE", "FR", "IT", "CH", "NL"], (62, 82, 114)),
    ("东亚", ["CN", "JP", "KR", "TW", "HK"], (44, 98, 116)),
    ("亚非中东", ["SG", "IN", "TR", "ZA"], (68, 76, 102)),
    ("大洋洲", ["AU", "NZ"], (46, 90, 96)),
]

COUNTRY_META = {
    "US": ("美国", "840", -98.5, 39.5),
    "CA": ("加拿大", "124", -106.0, 56.5),
    "MX": ("墨西哥", "484", -102.0, 23.5),
    "BR": ("巴西", "076", -51.5, -13.5),
    "AR": ("阿根廷", "032", -64.5, -34.5),
    "CO": ("哥伦比亚", "170", -73.5, 4.0),
    "GB": ("英国", "826", -2.4, 54.0),
    "DE": ("德国", "276", 10.6, 51.3),
    "FR": ("法国", "250", 2.3, 46.6),
    "IT": ("意大利", "380", 12.7, 42.3),
    "CH": ("瑞士", "756", 8.2, 46.8),
    "NL": ("荷兰", "528", 5.4, 52.3),
    "CN": ("中国", "156", 104.2, 35.8),
    "JP": ("日本", "392", 138.2, 36.2),
    "KR": ("韩国", "410", 127.8, 36.4),
    "TW": ("台湾", "158", 121.0, 23.7),
    "HK": ("香港", "344", 114.17, 22.32),
    "SG": ("新加坡", "702", 103.82, 1.35),
    "IN": ("印度", "356", 78.9, 21.8),
    "TR": ("土耳其", "792", 35.2, 39.0),
    "ZA": ("南非", "710", 24.5, -29.0),
    "AU": ("澳大利亚", "036", 134.5, -25.2),
    "NZ": ("新西兰", "554", 172.5, -41.5),
}

ISO_TO_CC = {v[1]: k for k, v in COUNTRY_META.items()}
CC_TO_CONT = {}
CONT_COLOR = {}
for cn, cclist, col in WORLD_CONTINENTS:
    CONT_COLOR[cn] = col
    for cc in cclist:
        CC_TO_CONT[cc] = cn


# ------------------------------------------------------------- Projections
def make_albers(phi1_deg=25.0, phi2_deg=47.0, lam0_deg=105.0, phi0_deg=35.0):
    phi1 = math.radians(phi1_deg)
    phi2 = math.radians(phi2_deg)
    lam0 = math.radians(lam0_deg)
    phi0 = math.radians(phi0_deg)
    n = 0.5 * (math.sin(phi1) + math.sin(phi2))
    c = math.cos(phi1) ** 2 + 2.0 * n * math.sin(phi1)
    rho0 = math.sqrt(max(c - 2.0 * n * math.sin(phi0), 1e-12)) / n

    def project(lon_deg, lat_deg):
        phi = math.radians(max(min(lat_deg, 85.0), -85.0))
        lam = math.radians(lon_deg)
        theta = n * (lam - lam0)
        rho = math.sqrt(max(c - 2.0 * n * math.sin(phi), 1e-12)) / n
        return (rho * math.sin(theta), rho0 - rho * math.cos(theta))
    return project


# World Robinson projection (vintage atlas aesthetic, zero polar flat-clip, zero +/-180 tear)
WORLD_LON0, WORLD_LON1 = -170.0, 180.0
WORLD_LAT0, WORLD_LAT1 = -56.0, 84.0

# Standard Arthur Robinson (1963) lookup table (every 5 deg of |lat| from 0..90)
_ROBINSON_X = [
    1.0000, 0.9986, 0.9954, 0.9900, 0.9822, 0.9730,
    0.9600, 0.9427, 0.9216, 0.8962, 0.8679, 0.8350,
    0.7986, 0.7597, 0.7186, 0.6732, 0.6213, 0.5722, 0.5322,
]
_ROBINSON_Y = [
    0.0000, 0.0620, 0.1240, 0.1860, 0.2480, 0.3100,
    0.3720, 0.4340, 0.4958, 0.5571, 0.6176, 0.6769,
    0.7346, 0.7903, 0.8435, 0.8936, 0.9394, 0.9761, 1.0000,
]


def robinson_raw(lon_deg, lat_deg):
    lc = max(WORLD_LON0, min(WORLD_LON1, lon_deg))
    ac = max(WORLD_LAT0, min(WORLD_LAT1, lat_deg))
    alat = abs(ac)
    f = alat / 5.0
    i = min(17, int(f))
    t = f - i
    px = _ROBINSON_X[i] + (_ROBINSON_X[i + 1] - _ROBINSON_X[i]) * t
    py = _ROBINSON_Y[i] + (_ROBINSON_Y[i + 1] - _ROBINSON_Y[i]) * t
    # Robinson standard scale ratio: X = 0.8487 * lon_rad * px, Y = 1.3523 * py * sign
    x = 0.8487 * math.radians(lc) * px
    y = 1.3523 * py * (1.0 if ac >= 0.0 else -1.0)
    return (x, y)


def make_world_to_ui():
    # Sample outer extrema of the clipped globe
    xs, ys = [], []
    for lat in range(int(WORLD_LAT0), int(WORLD_LAT1) + 1, 2):
        for lon in (WORLD_LON0, WORLD_LON1):
            rx, ry = robinson_raw(lon, lat)
            xs.append(rx); ys.append(ry)
    x0, x1 = min(xs), max(xs)
    y0, y1 = min(ys), max(ys)
    dx, dy = x1 - x0, y1 - y0
    pad_x, pad_y = 2.0, 38.0
    avail_w = MAP_W - pad_x * 2.0
    avail_h = MAP_H - pad_y * 2.0
    sx = avail_w / dx
    # Mild vertical lift (max 1.24x of sx) keeps continents balanced without stretching Europe
    sy = min(avail_h / dy, sx * 1.24)
    ox = pad_x + (avail_w - dx * sx) * 0.5
    oy = pad_y + (avail_h - dy * sy) * 0.44

    def to_ui(lon, lat):
        rx, ry = robinson_raw(lon, lat)
        ux = ox + (rx - x0) * sx
        uy = oy + (y1 - ry) * sy
        return (ux, uy)

    return to_ui


# ------------------------------------------------------------- Retro Cartography Canvas
def make_ocean_canvas(compass_xy=(34.0, 162.0), graticule_step=None, world_to_ui=None):
    """Deep indigo radial vignette (r0=0) + crisp graticule + subtle compass rose watermark."""
    hw, hh = FW, FH
    vig = Image.new("RGBA", (hw, hh))
    px = vig.load()
    cx, cy = hw * 0.50, hh * 0.46
    max_r = math.hypot(hw * 0.62, hh * 0.64)
    for y in range(hh):
        dy = y - cy
        for x in range(hw):
            t = min(1.0, math.hypot(x - cx, dy) / max_r)
            s = t * t * (3.0 - 2.0 * t)
            r = int(28 + (10 - 28) * s)
            g = int(49 + (17 - 49) * s)
            b = int(75 + (26 - 75) * s)
            px[x, y] = (r, g, b, 255)
    img = vig.resize((DW, DH), Image.BICUBIC)

    grid = Image.new("RGBA", (DW, DH), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid)
    line_col = (132, 180, 218, 26)
    lw = SUPERSAMPLE  # 1px @2x crisp
    if world_to_ui is not None:
        # Curved Robinson graticule meridians and horizontal parallels
        for lon in range(-150, 181, 30):
            pts = [
                (world_to_ui(lon, lat)[0] * DRAW_SCALE, world_to_ui(lon, lat)[1] * DRAW_SCALE)
                for lat in range(int(WORLD_LAT0), int(WORLD_LAT1) + 1, 4)
            ]
            gd.line(pts, fill=line_col, width=lw)
        for lat in range(-40, 81, 20):
            pts = [
                (world_to_ui(lon, lat)[0] * DRAW_SCALE, world_to_ui(lon, lat)[1] * DRAW_SCALE)
                for lon in range(int(WORLD_LON0), int(WORLD_LON1) + 1, 5)
            ]
            col = (176, 208, 232, 42) if lat == 0 else line_col
            gd.line(pts, fill=col, width=lw)
    else:
        step = graticule_step or 40
        for x in range(step * DRAW_SCALE, DW, step * DRAW_SCALE):
            gd.line([(x, 0), (x, DH)], fill=line_col, width=lw)
        for y in range(step * DRAW_SCALE, DH, step * DRAW_SCALE):
            gd.line([(0, y), (DW, y)], fill=line_col, width=lw)

    # Nautical compass rose watermark
    rcx, rcy = int(compass_xy[0] * DRAW_SCALE), int(compass_xy[1] * DRAW_SCALE)
    rr = 24 * DRAW_SCALE
    c_col = (206, 178, 118, 34)
    c_col_dim = (146, 184, 216, 22)
    gd.ellipse([rcx - rr, rcy - rr, rcx + rr, rcy + rr], outline=c_col_dim, width=lw)
    r2 = int(rr * 0.72)
    gd.ellipse([rcx - r2, rcy - r2, rcx + r2, rcy + r2], outline=c_col_dim, width=lw)
    for k in range(8):
        ang = k * math.pi / 4.0
        length = rr * (1.08 if k % 2 == 0 else 0.76)
        x1 = rcx + math.sin(ang) * length
        y1 = rcy - math.cos(ang) * length
        gd.line([(rcx, rcy), (x1, y1)], fill=(c_col if k % 2 == 0 else c_col_dim),
                width=(lw * 2 if k == 0 else lw))
    tip = (rcx, rcy - int(rr * 1.06))
    lpt = (rcx - 5 * SUPERSAMPLE, rcy - int(rr * 0.44))
    rpt = (rcx + 5 * SUPERSAMPLE, rcy - int(rr * 0.44))
    gd.polygon([tip, lpt, (rcx, rcy - int(rr * 0.52))], fill=c_col)
    gd.polygon([tip, rpt, (rcx, rcy - int(rr * 0.52))], outline=c_col)

    return Image.alpha_composite(img, grid)


def apply_viewport_frame_final(img):
    """Apply crisp 1px warm top brass bezel + recessed top shadow + seamless #0A111A bottom fade."""
    ov = Image.new("RGBA", (FW, FH), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    shadow_h = 18
    for y in range(shadow_h):
        t = 1.0 - (y / float(shadow_h))
        od.line([(0, y), (FW - 1, y)], fill=(3, 6, 12, int(120 * t * t)))
    # Soft fade into #0A111A (10,17,26) at bottom edge for seamless MiniBar-hidden height (367pt)
    fade_h = 44
    for i in range(fade_h):
        t = (i + 1) / float(fade_h)
        od.line([(0, FH - fade_h + i), (FW - 1, FH - fade_h + i)], fill=(10, 17, 26, int(255 * t * t)))
    od.line([(0, 0), (0, FH - 1)], fill=(4, 8, 14, 120), width=1)
    od.line([(FW - 1, 0), (FW - 1, FH - 1)], fill=(4, 8, 14, 120), width=1)
    od.line([(1, 1), (FW - 2, 1)], fill=(198, 158, 78, 178), width=2)
    return Image.alpha_composite(img, ov)


def draw_glow_coastline(base, all_polys_px, halo_col=(112, 194, 232, 34)):
    """Dual-layer soft outer coastal glow drawn at supersampled resolution beneath filled land."""
    glow = Image.new("RGBA", (DW, DH), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    w_outer = 6 * SUPERSAMPLE
    w_inner = 2 * SUPERSAMPLE
    inner_col = (halo_col[0], halo_col[1], halo_col[2], min(255, int(halo_col[3] * 1.9)))
    for pts in all_polys_px:
        if len(pts) >= 3:
            loop = pts + [pts[0]]
            gd.line(loop, fill=halo_col, width=w_outer, joint="curve")
            gd.line(loop, fill=inner_col, width=w_inner, joint="curve")
    return Image.alpha_composite(base, glow)


def rdp_open(points, eps):
    if len(points) < 3:
        return list(points)
    x1, y1 = points[0]
    x2, y2 = points[-1]
    dx, dy = x2 - x1, y2 - y1
    norm = math.hypot(dx, dy)
    max_d, idx = -1.0, 0
    for i in range(1, len(points) - 1):
        px, py = points[i]
        if norm < 1e-12:
            d = math.hypot(px - x1, py - y1)
        else:
            d = abs(dy * px - dx * py + x2 * y1 - y2 * x1) / norm
        if d > max_d:
            max_d, idx = d, i
    if max_d > eps:
        left = rdp_open(points[:idx + 1], eps)
        right = rdp_open(points[idx:], eps)
        return left[:-1] + right
    return [points[0], points[-1]]


def simplify_ring(ring, eps=0.40, min_area=0.6):
    if len(ring) < 4:
        return None
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    if (max(xs) - min(xs)) * (max(ys) - min(ys)) < min_area:
        return None
    mid = len(ring) // 2
    p1 = rdp_open(ring[:mid + 1], eps)
    p2 = rdp_open(ring[mid:], eps)
    out = p1[:-1] + p2
    if len(out) < 4:
        return None
    dec = 2 if eps < 0.25 else 1
    return [[round(x, dec), round(y, dec)] for x, y in out]


def ring_bbox(pts):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return [min(xs), min(ys), max(xs), max(ys)]


def union_bbox(bboxes):
    if not bboxes:
        return [0.0, 0.0, MAP_W, MAP_H]
    return [
        round(min(b[0] for b in bboxes), 1),
        round(min(b[1] for b in bboxes), 1),
        round(max(b[2] for b in bboxes), 1),
        round(max(b[3] for b in bboxes), 1),
    ]


def poly_area(pts):
    a = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        a += x1 * y2 - x2 * y1
    return abs(a) * 0.5


def rects_overlap(a, b, pad=0.0):
    ax, ay, aw, ah = a
    bx, by, bw, bh = b
    return not (ax + aw + pad <= bx or bx + bw + pad <= ax or ay + ah + pad <= by or by + bh + pad <= ay)


def relax_labels(items, w_fn, h_fn, bounds=(6.0, 6.0, MAP_W - 6.0, MAP_H - 6.0),
                 pad=3.0, anchor_pull=0.08, max_iter=360):
    """Spring-anchored overlap resolution preserving true geographic relative positions."""
    bx0, by0, bx1, by1 = bounds
    anchors = [[it["ax"], it["ay"]] for it in items]
    pos = [[it["ax"], it["ay"]] for it in items]
    dims = [(w_fn(it), h_fn(it)) for it in items]
    for _ in range(max_iter):
        moved = False
        # Gentle spring pull back toward real geographic anchor
        if anchor_pull > 0:
            for i in range(len(items)):
                pos[i][0] += (anchors[i][0] - pos[i][0]) * anchor_pull
                pos[i][1] += (anchors[i][1] - pos[i][1]) * anchor_pull
        for i in range(len(items)):
            wi, hi = dims[i]
            ri = (pos[i][0] - wi / 2, pos[i][1] - hi / 2, wi, hi)
            for j in range(i + 1, len(items)):
                wj, hj = dims[j]
                rj = (pos[j][0] - wj / 2, pos[j][1] - hj / 2, wj, hj)
                if rects_overlap(ri, rj, pad):
                    # Use anchor vector sign so E-W / N-S ordering is preserved!
                    adx = anchors[j][0] - anchors[i][0]
                    ady = anchors[j][1] - anchors[i][1]
                    dx = pos[j][0] - pos[i][0]
                    dy = pos[j][1] - pos[i][1]
                    ox = (wi + wj) / 2 + pad - abs(dx)
                    oy = (hi + hj) / 2 + pad - abs(dy)
                    # Prefer separating along the dominant anchor direction when meaningful
                    if abs(adx) > abs(ady) * 0.65 and ox > 0:
                        sgn = 1.0 if adx >= 0 else -1.0
                        shift = max(ox * 0.55, 0.8) * sgn
                        pos[i][0] -= shift
                        pos[j][0] += shift
                    elif abs(ady) > abs(adx) * 0.65 and oy > 0:
                        sgn = 1.0 if ady >= 0 else -1.0
                        shift = max(oy * 0.55, 0.8) * sgn
                        pos[i][1] -= shift
                        pos[j][1] += shift
                    elif ox < oy:
                        sgn = 1.0 if (adx if abs(adx) > 0.2 else dx) >= 0 else -1.0
                        shift = (ox * 0.55) * sgn
                        pos[i][0] -= shift
                        pos[j][0] += shift
                    else:
                        sgn = 1.0 if (ady if abs(ady) > 0.2 else dy) >= 0 else -1.0
                        shift = (oy * 0.55) * sgn
                        pos[i][1] -= shift
                        pos[j][1] += shift
                    moved = True
            pos[i][0] = max(bx0 + wi / 2, min(bx1 - wi / 2, pos[i][0]))
            pos[i][1] = max(by0 + hi / 2, min(by1 - hi / 2, pos[i][1]))
        if not moved:
            break
    # Final strict non-overlap pass (zero spring)
    for _ in range(120):
        moved = False
        for i in range(len(items)):
            wi, hi = dims[i]
            ri = (pos[i][0] - wi / 2, pos[i][1] - hi / 2, wi, hi)
            for j in range(i + 1, len(items)):
                wj, hj = dims[j]
                rj = (pos[j][0] - wj / 2, pos[j][1] - hj / 2, wj, hj)
                if rects_overlap(ri, rj, pad):
                    dx = pos[j][0] - pos[i][0]
                    dy = pos[j][1] - pos[i][1]
                    ox = (wi + wj) / 2 + pad - abs(dx)
                    oy = (hi + hj) / 2 + pad - abs(dy)
                    if ox < oy:
                        sgn = 1.0 if dx >= 0 else -1.0
                        pos[i][0] -= ox * 0.52 * sgn
                        pos[j][0] += ox * 0.52 * sgn
                    else:
                        sgn = 1.0 if dy >= 0 else -1.0
                        pos[i][1] -= oy * 0.52 * sgn
                        pos[j][1] += oy * 0.52 * sgn
                    moved = True
            pos[i][0] = max(bx0 + wi / 2, min(bx1 - wi / 2, pos[i][0]))
            pos[i][1] = max(by0 + hi / 2, min(by1 - hi / 2, pos[i][1]))
        if not moved:
            break
    for i, it in enumerate(items):
        it["lx"] = round(pos[i][0], 1)
        it["ly"] = round(pos[i][1], 1)


def compute_region_zoom(bbox, pad=0.78, min_scale=1.35, max_scale=3.4):
    """Compute isotropic zoom framed comfortably in full 320x321 canvas (focus Y=148pt)."""
    x0, y0, x1, y1 = bbox
    bw = max(x1 - x0, 20.0)
    bh = max(y1 - y0, 18.0)
    # Use upper playable height (~246pt) so zoomed regions stay clear of top hint & bottom sheet
    usable_h = MAP_H - 72.0
    sx = (MAP_W * pad) / bw
    sy = (usable_h * pad) / bh
    s = max(min_scale, min(max_scale, min(sx, sy)))
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    target_cy = 148.0
    tx = MAP_W * 0.5 - cx * s
    ty = target_cy - cy * s
    return (round(s, 3), round(tx, 2), round(ty, 2))


# ------------------------------------------------------------- CHINA MAP
def build_china():
    with open(CN_GEO_SRC, "r", encoding="utf-8") as f:
        geo = json.load(f)
    with open(CN_STATIONS_SRC, "r", encoding="utf-8") as f:
        cn_data = json.load(f)

    nat_count = len(cn_data.get("national", []))
    prov_counts = defaultdict(int)
    for st in cn_data.get("provinces", []):
        prov_counts[st["p"]] += 1

    proj = make_albers()
    raw_provs = {}
    all_pts = []

    for feat in geo["features"]:
        name_full = feat["properties"].get("name", "")
        geom = feat.get("geometry") or {}
        gtype = geom.get("type", "")
        coords = geom.get("coordinates", [])
        if name_full == "" or "十段线" in name_full or "南海" in name_full or feat["properties"].get("adcode") == 100000:
            continue
        short = PROV_SHORT.get(name_full, "")
        if not short:
            continue
        polys = coords if gtype == "MultiPolygon" else ([coords] if gtype == "Polygon" else [])
        proj_rings = []
        last_pt = (0.0, 0.0)
        for poly in polys:
            if not poly:
                continue
            outer = [proj(pt[0], pt[1]) for pt in poly[0]]
            if len(outer) >= 3:
                proj_rings.append(outer)
                all_pts.extend(outer)
                last_pt = outer[0]
        center = feat["properties"].get("center") or feat["properties"].get("centroid")
        anchor = proj(center[0], center[1]) if center and len(center) == 2 else last_pt
        raw_provs[short] = (proj_rings, anchor)

    ys = [p[1] for p in all_pts]
    min_y, max_y = min(ys), max(ys)
    main_y_min = raw_provs["海南"][1][1] - (max_y - min_y) * 0.075
    main_pts = [p for p in all_pts if p[1] >= main_y_min]
    mx0 = min(p[0] for p in main_pts)
    mx1 = max(p[0] for p in main_pts)
    my0 = min(p[1] for p in main_pts)
    my1 = max(p[1] for p in main_pts)

    # Spacious full-canvas framing: clear top status capsule & bottom 34pt minimized sheet bar
    pad_l, pad_r, pad_t, pad_b = 10.0, 16.0, 38.0, 48.0
    avail_w = MAP_W - pad_l - pad_r
    avail_h = MAP_H - pad_t - pad_b
    sc = min(avail_w / (mx1 - mx0), avail_h / (my1 - my0))
    draw_w = (mx1 - mx0) * sc
    draw_h = (my1 - my0) * sc
    ox = pad_l + (avail_w - draw_w) * 0.42
    oy = pad_t + (avail_h - draw_h) * 0.46

    def to_ui(mp):
        ux = ox + (mp[0] - mx0) * sc
        uy = oy + (my1 - mp[1]) * sc
        return (ux, uy)

    img = make_ocean_canvas(compass_xy=(38.0, 240.0), graticule_step=44)

    all_px_rings = []
    prov_ui_rings = {}
    for p, (rings, _) in raw_provs.items():
        u_rings, p_rings = [], []
        for r in rings:
            ur = [to_ui(mp) for mp in r]
            if p == "海南" and max(pt[1] for pt in ur) > oy + draw_h + 14.0:
                continue
            u_rings.append(ur)
            pr = [(pt[0] * DRAW_SCALE, pt[1] * DRAW_SCALE) for pt in ur]
            p_rings.append(pr)
            all_px_rings.append(pr)
        prov_ui_rings[p] = (u_rings, p_rings)

    img = draw_glow_coastline(img, all_px_rings, halo_col=(114, 198, 236, 34))

    draw = ImageDraw.Draw(img, "RGBA")
    for p, (_, p_rings) in prov_ui_rings.items():
        col = CN_REGION_COLOR[PROV_TO_REGION.get(p, "华东")]
        fill_col = (col[0], col[1], col[2], 246)
        for pr in p_rings:
            if len(pr) >= 3:
                draw.polygon(pr, fill=fill_col)
    border_w = max(2, int(round(0.65 * DRAW_SCALE)))
    for p, (_, p_rings) in prov_ui_rings.items():
        for pr in p_rings:
            if len(pr) >= 3:
                draw.line(pr + [pr[0]], fill=(104, 152, 186, 224), width=border_w, joint="curve")

    # SCS Inset box
    sx, sy, sw, sh = SCS_BOX
    draw.rectangle([sx * DRAW_SCALE, sy * DRAW_SCALE, (sx + sw) * DRAW_SCALE, (sy + sh) * DRAW_SCALE],
                   fill=(12, 22, 34, 235), outline=(186, 150, 78, 175), width=SUPERSAMPLE * 2)
    scs_lon0, scs_lon1, scs_lat0, scs_lat1 = 105.0, 123.5, 3.0, 25.5

    def scs_pt(lon, lat):
        x = sx + (lon - scs_lon0) / (scs_lon1 - scs_lon0) * sw
        y = sy + (scs_lat1 - lat) / (scs_lat1 - scs_lat0) * sh
        return (x * DRAW_SCALE, y * DRAW_SCALE)

    for feat in geo["features"]:
        nf = feat["properties"].get("name", "")
        sh_name = PROV_SHORT.get(nf, "")
        if sh_name in ("海南", "台湾", "广东", "广西", "福建", "香港", "澳门"):
            geom = feat.get("geometry") or {}
            polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
            col = CN_REGION_COLOR[PROV_TO_REGION[sh_name]]
            for poly in polys:
                if not poly:
                    continue
                pts = [scs_pt(pt[0], pt[1]) for pt in poly[0]]
                pts_in = [(max(sx * DRAW_SCALE + 4, min((sx + sw) * DRAW_SCALE - 4, x)),
                           max(sy * DRAW_SCALE + 4, min((sy + sh) * DRAW_SCALE - 4, y))) for x, y in pts]
                if len(pts_in) >= 3:
                    draw.polygon(pts_in, fill=(col[0], col[1], col[2], 215), outline=(96, 146, 180, 190))
    dashes = [
        (119.5, 21.8), (118.8, 19.2), (118.6, 16.5), (118.0, 13.8),
        (116.8, 10.9), (114.6, 8.2), (112.0, 6.2), (109.8, 7.6), (108.8, 11.4), (108.4, 15.0)
    ]
    for i in range(len(dashes) - 1):
        p0, p1 = scs_pt(*dashes[i]), scs_pt(*dashes[i + 1])
        mx, my = (p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5
        q0 = ((p0[0] + mx) * 0.5, (p0[1] + my) * 0.5)
        q1 = ((mx + p1[0]) * 0.5, (my + p1[1]) * 0.5)
        draw.line([q0, q1], fill=(196, 164, 102, 232), width=SUPERSAMPLE * 2)

    # 3x LANCZOS downsample to 640x404 px
    final_img = img.resize((FW, FH), Image.LANCZOS)
    final_img = apply_viewport_frame_final(final_img)
    out_png = os.path.join(RES_DIR, "map_china_base@2x.png")
    final_img.convert("RGB").save(out_png, "PNG", optimize=True)

    # Build JSON with tightened rings (eps=0.38 keeps curves smooth on zoom!)
    provinces_json = {}
    region_bboxes = defaultdict(list)
    region_counts = defaultdict(int)
    region_anchors = defaultdict(list)

    for p in sorted(raw_provs.keys()):
        _, anchor_mp = raw_provs[p]
        ax, ay = to_ui(anchor_mp)
        ax = round(max(6.0, min(MAP_W - 6.0, ax)), 1)
        ay = round(max(6.0, min(MAP_H - 6.0, ay)), 1)
        u_rings, _ = prov_ui_rings[p]
        simp_rings, p_bboxes = [], []
        ranked = sorted(u_rings, key=poly_area, reverse=True)
        for ur in ranked[:6]:
            sr = simplify_ring(ur, eps=0.40, min_area=0.45)
            if sr:
                simp_rings.append(sr)
                p_bboxes.append(ring_bbox(sr))
        bb = union_bbox(p_bboxes) if p_bboxes else [round(ax - 4, 1), round(ay - 4, 1), round(ax + 4, 1), round(ay + 4, 1)]
        reg = PROV_TO_REGION[p]
        cnt = prov_counts.get(p, 0)
        region_counts[reg] += cnt
        region_bboxes[reg].append(bb)
        region_anchors[reg].append((ax, ay))
        provinces_json[p] = {
            "region": reg,
            "count": cnt,
            "ax": ax,
            "ay": ay,
            "bbox": bb,
            "rings": simp_rings,
        }

    # Verify China geographic orientation (HARD GATE)
    def py(name): return provinces_json[name]["ay"]
    def px(name): return provinces_json[name]["ax"]
    assert py("黑龙江") < py("北京") < py("上海") < py("广东") < py("海南"), \
        f"China N-S FAIL: {py('黑龙江'), py('北京'), py('上海'), py('广东'), py('海南')}"
    assert px("新疆") < px("四川") < px("湖北") < px("上海") < px("黑龙江"), \
        f"China E-W FAIL: {px('新疆'), px('四川'), px('湖北'), px('上海'), px('黑龙江')}"

    # Level-1 region capsules
    reg_items = []
    for rn, plist, col in CN_REGIONS:
        pts = region_anchors[rn]
        bb = union_bbox(region_bboxes[rn])
        ax = sum(p[0] for p in pts) / len(pts)
        ay = sum(p[1] for p in pts) / len(pts)
        if rn == "西北": ax, ay = ax - 8, ay - 2
        if rn == "华北": ax, ay = ax + 2, ay - 6
        if rn == "华东": ax, ay = ax + 4, ay + 4
        if rn == "华南": ax, ay = ax + 2, ay + 10
        if rn == "西南": ax, ay = ax - 6, ay + 2
        # Gentle zoom cap for compact regions (e.g. 华南) so Hainan/Guangdong stay nicely framed
        max_sc = 2.85 if rn == "华南" else 3.2
        pad_f = 0.78 if rn == "华南" else 0.78
        zoom = list(compute_region_zoom(bb, pad=pad_f, min_scale=1.35, max_scale=max_sc))
        reg_items.append({
            "name": rn,
            "count": region_counts[rn],
            "ax": ax,
            "ay": ay,
            "bbox": bb,
            "zoom": zoom,
            "provinces": plist,
            "color": list(col),
        })

    relax_labels(reg_items, lambda it: 50.0, lambda it: 17.0,
                 bounds=(8.0, 32.0, MAP_W - 62.0, MAP_H - 44.0), pad=4.0, anchor_pull=0.06)

    for i in range(len(reg_items)):
        a = (reg_items[i]["lx"] - 25, reg_items[i]["ly"] - 8.5, 50, 17)
        for j in range(i + 1, len(reg_items)):
            b = (reg_items[j]["lx"] - 25, reg_items[j]["ly"] - 8.5, 50, 17)
            assert not rects_overlap(a, b, 1.0), f"China region overlap: {reg_items[i]['name']} vs {reg_items[j]['name']}"

    # Level-2 zoomed province labels
    for r in reg_items:
        s, tx, ty = r["zoom"]
        sub = []
        for pname in r["provinces"]:
            pd = provinces_json[pname]
            sub.append({"name": pname, "ax": pd["ax"] * s + tx, "ay": pd["ay"] * s + ty})
        relax_labels(sub, lambda it: 40.0, lambda it: 16.0,
                     bounds=(24.0, 36.0, MAP_W - 24.0, MAP_H - 46.0), pad=4.0, anchor_pull=0.08)
        for it in sub:
            provinces_json[it["name"]]["lx"] = round((it["lx"] - tx) / s, 1)
            provinces_json[it["name"]]["ly"] = round((it["ly"] - ty) / s, 1)
        for i in range(len(sub)):
            a = (sub[i]["lx"] - 20, sub[i]["ly"] - 8, 40, 16)
            for j in range(i + 1, len(sub)):
                b = (sub[j]["lx"] - 20, sub[j]["ly"] - 8, 40, 16)
                assert not rects_overlap(a, b, 0.5), f"China prov overlap in {r['name']}: {sub[i]['name']} vs {sub[j]['name']}"

    out_json = {
        "width": MAP_W,
        "height": MAP_H,
        "nationalCount": nat_count,
        "scsBox": list(SCS_BOX),
        "regions": reg_items,
        "provinces": provinces_json,
    }
    json_path = os.path.join(RES_DIR, "map_china.json")
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(out_json, f, ensure_ascii=False, separators=(",", ":"))

    print(f"China OK: {out_png} ({os.path.getsize(out_png):,} B), {json_path} ({os.path.getsize(json_path):,} B)")
    for r in reg_items:
        print(f"  {r['name']}: zoom={r['zoom'][0]:.2f}x bbox={r['bbox']}")
    print(f"  34 provinces, nat={nat_count}, N-S & E-W & zero-overlap PASS")


# ------------------------------------------------------------- WORLD MAP
def decode_topo_arcs(topo):
    tf = topo["transform"]
    sx, sy = tf["scale"]
    tx, ty = tf["translate"]
    decoded = []
    for arc in topo["arcs"]:
        x = y = 0
        pts = []
        for dx, dy in arc:
            x += dx
            y += dy
            pts.append((x * sx + tx, y * sy + ty))
        decoded.append(pts)
    return decoded


def stitch_ring(arc_ids, arcs):
    ring = []
    for aid in arc_ids:
        pts = arcs[aid] if aid >= 0 else list(reversed(arcs[~aid]))
        if not ring:
            ring.extend(pts)
        else:
            ring.extend(pts[1:])
    return ring


def split_dateline_ring(lonlat_ring):
    crossed = False
    for i in range(1, len(lonlat_ring)):
        if abs(lonlat_ring[i][0] - lonlat_ring[i - 1][0]) > 180.0:
            crossed = True
            break
    if not crossed:
        return [(lonlat_ring, True)]
    east_pts = sum(1 for lon, _ in lonlat_ring if lon >= 0.0)
    if east_pts >= len(lonlat_ring) * 0.7:
        clipped = [(180.0 if lon < -90.0 else lon, lat) for lon, lat in lonlat_ring]
        return [(clipped, True)]
    chunks = []
    cur = [lonlat_ring[0]]
    for pt in lonlat_ring[1:]:
        if abs(pt[0] - cur[-1][0]) > 180.0:
            if len(cur) >= 3:
                chunks.append(cur)
            cur = [pt]
        else:
            cur.append(pt)
    if len(cur) >= 3:
        chunks.append(cur)
    if not chunks:
        return []
    return [(max(chunks, key=len), False)]


def world_bg_color(lon, lat):
    if lat < -54.0:
        return None
    if lon < -30.0:
        return (36, 58, 76) if lat > 12.0 else (34, 64, 68)
    if lon < 60.0 and lat >= 34.0:
        return (42, 58, 82)
    if lon < 52.0 and lat < 34.0:
        return (48, 56, 74)
    if lon >= 110.0 and lat < -8.0:
        return (36, 64, 72)
    return (36, 60, 78)


def is_overseas_outlier(cc, lonlat_seg):
    """Exclude overseas territories (e.g. French Guiana!) from country focus rings/bboxes."""
    avg_lon = sum(p[0] for p in lonlat_seg) / len(lonlat_seg)
    avg_lat = sum(p[1] for p in lonlat_seg) / len(lonlat_seg)
    if cc == "FR" and (avg_lon < -10.0 or avg_lat < 38.0):
        return True
    if cc == "NL" and avg_lat < 45.0:
        return True
    if cc == "GB" and avg_lat < 45.0:
        return True
    if cc == "US" and avg_lon < -130.0 and avg_lat > 52.0:
        return False  # Keep Alaska in drawn rings, exclude from continental US focus bbox below
    return False


def build_world():
    with open(WORLD_TOPO_SRC, "r", encoding="utf-8") as f:
        topo = json.load(f)
    with open(WORLD_STATIONS_SRC, "r", encoding="utf-8") as f:
        ws = json.load(f)

    featured_cnt = len(ws.get("featured", []))
    country_counts = {cc.upper(): len(lst) for cc, lst in ws.get("countries", {}).items()}

    to_ui = make_world_to_ui()
    arcs = decode_topo_arcs(topo)
    img = make_ocean_canvas(compass_xy=(38.0, 248.0), world_to_ui=to_ui)

    bg_polys = []        # (pr, col, closed, ur)
    target_polys = defaultdict(list)  # cc -> list of (ur, pr, is_outlier)
    all_px_rings = []

    for geom in topo["objects"]["countries"]["geometries"]:
        iso = str(geom.get("id") or "").zfill(3)
        cc = ISO_TO_CC.get(iso)
        gtype = geom.get("type", "")
        raw_arcs = geom.get("arcs", [])
        polys = raw_arcs if gtype == "MultiPolygon" else ([raw_arcs] if gtype == "Polygon" else [])
        for poly in polys:
            if not poly:
                continue
            ll = stitch_ring(poly[0], arcs)
            if len(ll) < 4:
                continue
            avg_lat = sum(p[1] for p in ll) / len(ll)
            avg_lon = sum(p[0] for p in ll) / len(ll)
            if avg_lat < -54.0 and not cc:
                continue
            for seg, closed in split_dateline_ring(ll):
                ur = [to_ui(lon, lat) for lon, lat in seg]
                xs = [p[0] for p in ur]
                if (max(xs) - min(xs)) > MAP_W * 0.78:
                    continue
                pr = [(p[0] * DRAW_SCALE, p[1] * DRAW_SCALE) for p in ur]
                if closed:
                    all_px_rings.append(pr)
                if cc:
                    outlier = is_overseas_outlier(cc, seg)
                    if outlier:
                        # Still draw French Guiana as neutral background land on overview!
                        col = world_bg_color(avg_lon, avg_lat)
                        if col:
                            bg_polys.append((pr, col, closed, ur))
                    else:
                        target_polys[cc].append((ur, pr))
                else:
                    col = world_bg_color(avg_lon, avg_lat)
                    if col:
                        bg_polys.append((pr, col, closed, ur))

    img = draw_glow_coastline(img, all_px_rings, halo_col=(112, 194, 232, 32))
    draw = ImageDraw.Draw(img, "RGBA")
    bg_bw = max(1, int(round(0.42 * DRAW_SCALE)))
    fg_bw = max(2, int(round(0.65 * DRAW_SCALE)))
    for pr, col, _, _ in bg_polys:
        draw.polygon(pr, fill=(col[0], col[1], col[2], 238))
    for pr, _, closed, _ in bg_polys:
        draw.line(pr + ([pr[0]] if closed else []), fill=(76, 114, 144, 148), width=bg_bw, joint="curve")
    for cc, plist in target_polys.items():
        col = CONT_COLOR[CC_TO_CONT[cc]]
        for _, pr in plist:
            draw.polygon(pr, fill=(col[0], col[1], col[2], 246))
    for cc, plist in target_polys.items():
        for _, pr in plist:
            draw.line(pr + [pr[0]], fill=(104, 152, 186, 224), width=fg_bw, joint="curve")

    final_img = img.resize((FW, FH), Image.LANCZOS)
    final_img = apply_viewport_frame_final(final_img)
    out_png = os.path.join(RES_DIR, "map_world_base@2x.png")
    final_img.convert("RGB").save(out_png, "PNG", optimize=True)

    # Compact background landmass rings for crisp zoomed vector baking
    bg_rings_json = []
    for _, _, closed, ur in sorted(bg_polys, key=lambda t: poly_area(t[3]), reverse=True):
        if not closed:
            continue
        sr = simplify_ring(ur, eps=0.65, min_area=1.2)
        if sr:
            bg_rings_json.append(sr)

    countries_json = {}
    for cc, (zh, iso, alon, alat) in COUNTRY_META.items():
        ax, ay = to_ui(alon, alat)
        ax = round(ax, 1)
        ay = round(ay, 1)
        plist = target_polys.get(cc, [])
        ranked = sorted([ur for ur, _ in plist], key=poly_area, reverse=True)
        simp_rings, cbbs = [], []
        c_eps = 0.14 if cc in ("GB", "FR", "DE", "IT", "CH", "NL") else 0.35
        for ur in ranked[:5]:
            sr = simplify_ring(ur, eps=c_eps, min_area=(0.15 if c_eps < 0.25 else 0.40))
            if sr:
                simp_rings.append(sr)
                cbbs.append(ring_bbox(sr))
        # For US, compute bbox from lower-48 ring (largest) so NA zoom frames mainland nicely
        if cc == "US" and cbbs:
            bb = ring_bbox(simp_rings[0])
        else:
            bb = union_bbox(cbbs) if cbbs else [round(ax - 5, 1), round(ay - 4, 1), round(ax + 5, 1), round(ay + 4, 1)]
        countries_json[cc] = {
            "name": zh,
            "continent": CC_TO_CONT[cc],
            "count": country_counts.get(cc, 0),
            "ax": ax,
            "ay": ay,
            "bbox": [round(v, 1) for v in bb],
            "rings": simp_rings,
        }

    # Verify World geographic orientation (HARD GATE)
    def cy(cc): return countries_json[cc]["ay"]
    def cx(cc): return countries_json[cc]["ax"]
    assert cy("GB") < cy("JP") < cy("BR") < cy("AU"), \
        f"World N-S FAIL: {cy('GB'), cy('JP'), cy('BR'), cy('AU')}"
    assert cx("US") < cx("GB") < cx("DE") < cx("CN") < cx("JP"), \
        f"World E-W FAIL: {cx('US'), cx('GB'), cx('DE'), cx('CN'), cx('JP')}"

    cont_items = []
    cont_anchors_hint = {}
    for cn, cclist, col in WORLD_CONTINENTS:
        xs = [countries_json[c]["ax"] for c in cclist]
        ys = [countries_json[c]["ay"] for c in cclist]
        cont_anchors_hint[cn] = (sum(xs) / len(xs), sum(ys) / len(ys))
    for cn, cclist, col in WORLD_CONTINENTS:
        cbbs = [countries_json[c]["bbox"] for c in cclist]
        bb = union_bbox(cbbs)
        ax, ay = cont_anchors_hint[cn]
        if cn == "北美": ax, ay = ax - 4.0, ay - 6.0
        elif cn == "拉美": ax, ay = ax + 2.0, ay + 6.0
        elif cn == "欧洲": ax, ay = ax, ay - 10.0
        elif cn == "东亚": ax, ay = ax + 4.0, ay - 2.0
        elif cn == "亚非中东": ax, ay = ax - 2.0, ay + 8.0
        elif cn == "大洋洲": ax, ay = ax + 2.0, ay + 6.0
        total = sum(countries_json[c]["count"] for c in cclist)
        max_sc = 6.5 if cn == "欧洲" else 3.6
        pad_f = 0.80 if cn == "欧洲" else 0.78
        zoom = list(compute_region_zoom(bb, pad=pad_f, min_scale=1.35, max_scale=max_sc))
        cont_items.append({
            "name": cn,
            "count": total,
            "ax": ax,
            "ay": ay,
            "bbox": bb,
            "zoom": zoom,
            "countries": cclist,
            "color": list(col),
        })

    relax_labels(cont_items, lambda it: 54.0, lambda it: 17.0,
                 bounds=(8.0, 32.0, MAP_W - 8.0, MAP_H - 44.0), pad=4.0, anchor_pull=0.06)
    for i in range(len(cont_items)):
        a = (cont_items[i]["lx"] - 27, cont_items[i]["ly"] - 8.5, 54, 17)
        for j in range(i + 1, len(cont_items)):
            b = (cont_items[j]["lx"] - 27, cont_items[j]["ly"] - 8.5, 54, 17)
            assert not rects_overlap(a, b, 1.0), f"World continent overlap: {cont_items[i]['name']} vs {cont_items[j]['name']}"

    # Level-2 country labels with directional spread relaxation
    for ct in cont_items:
        s, tx, ty = ct["zoom"]
        sub = []
        for cc in ct["countries"]:
            cd = countries_json[cc]
            sub.append({"cc": cc, "name": cd["name"], "ax": cd["ax"] * s + tx, "ay": cd["ay"] * s + ty})
        # Slight initial horizontal fan-out bias for tight European clusters while keeping true E-W/N-S order
        if ct["name"] == "欧洲":
            pw, ph = 38.0, 17.0
            # Give Europe generous horizontal spread while preserving real NW/N/NE/SW/S/SE topology
            for it in sub:
                if it["cc"] == "GB": it["ax"] -= 18.0
                elif it["cc"] == "FR": it["ax"] -= 14.0
                elif it["cc"] == "NL": it["ay"] -= 10.0
                elif it["cc"] == "DE": it["ax"] += 20.0
                elif it["cc"] == "CH": it["ax"] += 6.0; it["ay"] += 2.0
                elif it["cc"] == "IT": it["ax"] += 22.0; it["ay"] += 4.0
            relax_labels(sub, lambda it: pw, lambda it: ph,
                         bounds=(22.0, 36.0, MAP_W - 22.0, MAP_H - 46.0), pad=6.0, anchor_pull=0.14, max_iter=450)
        else:
            pw, ph = 42.0, 17.0
            relax_labels(sub, lambda it: pw, lambda it: ph,
                         bounds=(22.0, 36.0, MAP_W - 22.0, MAP_H - 46.0), pad=4.0, anchor_pull=0.08, max_iter=360)

        for it in sub:
            countries_json[it["cc"]]["lx"] = round((it["lx"] - tx) / s, 1)
            countries_json[it["cc"]]["ly"] = round((it["ly"] - ty) / s, 1)
        for i in range(len(sub)):
            a = (sub[i]["lx"] - pw / 2, sub[i]["ly"] - ph / 2, pw, ph)
            for j in range(i + 1, len(sub)):
                b = (sub[j]["lx"] - pw / 2, sub[j]["ly"] - ph / 2, pw, ph)
                assert not rects_overlap(a, b, 0.5), f"World country overlap in {ct['name']}: {sub[i]['name']} vs {sub[j]['name']}"

        if ct["name"] == "欧洲":
            eu = {it["cc"]: (it["lx"], it["ly"]) for it in sub}
            xs = [v[0] for v in eu.values()]
            x_span = max(xs) - min(xs)
            print(f"  Europe screen pills (zoom={s:.2f}x, xSpan={x_span:.1f}pt):")
            for cc in ["GB", "NL", "DE", "FR", "CH", "IT"]:
                print(f"    {cc} {countries_json[cc]['name']}: screen=({eu[cc][0]:.1f}, {eu[cc][1]:.1f})")
            assert eu["GB"][0] < eu["DE"][0], f"EU FAIL: GB.x ({eu['GB'][0]}) >= DE.x ({eu['DE'][0]})"
            assert eu["FR"][0] < eu["IT"][0], f"EU FAIL: FR.x ({eu['FR'][0]}) >= IT.x ({eu['IT'][0]})"
            assert x_span >= 90.0, f"EU FAIL: xSpan {x_span:.1f} < 90pt"

    out_json = {
        "width": MAP_W,
        "height": MAP_H,
        "featuredCount": featured_cnt,
        "continents": cont_items,
        "countries": countries_json,
        "bgRings": bg_rings_json,
    }
    json_path = os.path.join(RES_DIR, "map_world.json")
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(out_json, f, ensure_ascii=False, separators=(",", ":"))

    print(f"World OK: {out_png} ({os.path.getsize(out_png):,} B), {json_path} ({os.path.getsize(json_path):,} B)")
    for ct in cont_items:
        print(f"  {ct['name']}: zoom={ct['zoom'][0]:.2f}x bbox={ct['bbox']}")
    print(f"  6 continents, {len(countries_json)} countries, {len(bg_rings_json)} bgRings, feat={featured_cnt}, ALL GATES PASS")


if __name__ == "__main__":
    os.makedirs(RES_DIR, exist_ok=True)
    build_china()
    build_world()
