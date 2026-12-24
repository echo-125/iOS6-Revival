#!/usr/bin/env python3
"""
Pure-stdlib 4x supersampled skeuomorphic RetroRadio app icon generator.
Outputs full-bleed opaque RGB PNGs (no pre-rounded corners, no alpha) so
iOS 6 SpringBoard applies its native rounded gloss mask cleanly.
"""
import math
import os
import struct
import zlib

def clamp(x, lo=0.0, hi=1.0):
    return lo if x < lo else (hi if x > hi else x)

def lerp(a, b, t):
    return a + (b - a) * t

def mix(c1, c2, t):
    t = clamp(t)
    return (
        lerp(c1[0], c2[0], t),
        lerp(c1[1], c2[1], t),
        lerp(c1[2], c2[2], t),
    )

def in_round_rect(x, y, x0, y0, x1, y1, r):
    cx = max(x0 + r, min(x, x1 - r))
    cy = max(y0 + r, min(y, y1 - r))
    return (x - cx) ** 2 + (y - cy) ** 2 <= r ** 2

def dist_round_rect(x, y, x0, y0, x1, y1, r):
    dx = max(x0 + r - x, 0.0, x - (x1 - r))
    dy = max(y0 + r - y, 0.0, y - (y1 - r))
    outside = math.hypot(dx, dy) - r
    if outside > 0:
        return outside
    inside = min(x - x0, x1 - x, y - y0, y1 - y)
    return -inside

def shade_pixel(u, v):
    # u, v in [0, 1]
    # 1. Full-bleed rich walnut wood cabinet gradient + horizontal wood grain
    wood_top = (0.46, 0.27, 0.13)
    wood_bot = (0.16, 0.08, 0.03)
    col = mix(wood_top, wood_bot, v * 0.92 + 0.04)
    grain = 0.035 * math.sin(v * 95.0 + 1.8 * math.sin(u * 9.0)) + 0.018 * math.sin(v * 230.0)
    col = (col[0] + grain, col[1] + grain * 0.65, col[2] + grain * 0.35)

    # Warm corner vignette
    vig = math.hypot(u - 0.5, v - 0.45) * 0.55
    col = mix(col, (0.06, 0.03, 0.01), clamp(vig * 0.55))

    # Outer brass frame border (subtle recessed rim)
    d_outer = dist_round_rect(u, v, 0.08, 0.10, 0.92, 0.90, 0.07)
    if d_outer <= 0.0:
        # Dark interior housing
        col = mix((0.15, 0.13, 0.11), (0.07, 0.06, 0.05), v)
    if abs(d_outer) < 0.018:
        brass = mix((0.92, 0.76, 0.42), (0.52, 0.37, 0.16), v)
        col = mix(brass, col, abs(d_outer) / 0.018 * 0.45)

    # 2. Glowing amber backlit FM/AM tuning dial window (top half)
    dx0, dy0, dx1, dy1 = 0.14, 0.17, 0.86, 0.45
    if in_round_rect(u, v, dx0, dy0, dx1, dy1, 0.035):
        tv = (v - dy0) / (dy1 - dy0)
        dial_top = (1.00, 0.90, 0.60)
        dial_bot = (0.86, 0.56, 0.19)
        dcol = mix(dial_top, dial_bot, tv)
        # Warm inner lamp glow from center
        lamp = 1.0 - clamp(math.hypot((u - 0.5) * 1.4, (v - 0.30) * 3.0))
        dcol = mix(dcol, (1.0, 0.96, 0.80), lamp * 0.35)

        # Dark frequency baseline & ticks
        mid_y = (dy0 + dy1) * 0.54
        if abs(v - mid_y) < 0.008 and 0.18 <= u <= 0.82:
            dcol = mix(dcol, (0.28, 0.15, 0.05), 0.65)
        for i in range(17):
            tx = 0.18 + (0.64) * (i / 16.0)
            half_h = 0.052 if i % 4 == 0 else 0.028
            lw = 0.008 if i % 4 == 0 else 0.0045
            if abs(u - tx) < lw and abs(v - mid_y) < half_h:
                dcol = mix(dcol, (0.22, 0.12, 0.04), 0.82)

        # Glowing red tuning needle
        needle_u = 0.60
        if abs(u - needle_u) < 0.011 and dy0 + 0.02 <= v <= dy1 - 0.02:
            dcol = (0.88, 0.16, 0.10)
        elif abs(u - needle_u) < 0.024 and dy0 + 0.02 <= v <= dy1 - 0.02:
            dcol = mix(dcol, (0.95, 0.25, 0.14), 0.28)

        # Glass reflection on upper half of dial
        if tv < 0.48:
            dcol = mix(dcol, (1.0, 1.0, 1.0), 0.26 * (1.0 - tv / 0.48))

        # Inner shadow top edge
        if tv < 0.10:
            dcol = mix(dcol, (0.30, 0.16, 0.04), (1.0 - tv / 0.10) * 0.45)

        col = dcol

    # 3. Perforated dark speaker grille (bottom half)
    gx0, gy0, gx1, gy1 = 0.14, 0.51, 0.86, 0.83
    if in_round_rect(u, v, gx0, gy0, gx1, gy1, 0.035):
        gv = (v - gy0) / (gy1 - gy0)
        gcol = mix((0.24, 0.21, 0.19), (0.11, 0.10, 0.09), gv)
        # Grid of recessed circular speaker holes
        nx, ny = 12, 6
        px = ((u - gx0) / (gx1 - gx0)) * nx
        py = ((v - gy0) / (gy1 - gy0)) * ny
        fx = (px - math.floor(px)) - 0.5
        fy = (py - math.floor(py)) - 0.5
        rr = math.hypot(fx, fy)
        if rr < 0.26:
            gcol = mix((0.03, 0.02, 0.02), (0.09, 0.08, 0.07), rr / 0.26)
        elif rr < 0.34 and fy > 0:
            gcol = mix(gcol, (0.38, 0.34, 0.30), 0.35)
        col = gcol

    # 4. Central brass & ivory tuning emblem on grille
    ex, ey = 0.50, 0.67
    er = math.hypot(u - ex, v - ey)
    if er < 0.115:
        if er > 0.092:
            # Outer dark shadow ring
            col = (0.06, 0.04, 0.02)
        elif er > 0.064:
            # Metallic brushed brass ring
            ang = math.atan2(v - ey, u - ex)
            sheen = 0.5 + 0.5 * math.cos(ang + 1.0)
            col = mix((0.55, 0.38, 0.16), (0.98, 0.84, 0.48), sheen)
        else:
            # Glowing jewel center
            center_glow = 1.0 - (er / 0.064)
            col = mix((0.72, 0.48, 0.18), (1.00, 0.90, 0.60), center_glow)

    # 5. Subtle full-icon top bevel highlight
    if v < 0.035:
        col = mix(col, (1.0, 0.94, 0.84), (1.0 - v / 0.035) * 0.22)

    return (
        int(clamp(col[0]) * 255.0 + 0.5),
        int(clamp(col[1]) * 255.0 + 0.5),
        int(clamp(col[2]) * 255.0 + 0.5),
    )

def write_rgb_png(path, width, height, pixels_rgb):
    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)  # filter type None
        row_start = y * stride
        raw.extend(pixels_rgb[row_start:row_start + stride])
    def chunk(tag, data):
        c = tag + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)  # 8-bit RGB, no alpha
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)

def render_icon(size, ss=4):
    hi = size * ss
    buf = bytearray(size * size * 3)
    inv_ss2 = 1.0 / (ss * ss)
    for y in range(size):
        for x in range(size):
            ar = ag = ab = 0
            for sy in range(ss):
                v = (y * ss + sy + 0.5) / hi
                for sx in range(ss):
                    u = (x * ss + sx + 0.5) / hi
                    r, g, b = shade_pixel(u, v)
                    ar += r
                    ag += g
                    ab += b
            idx = (y * size + x) * 3
            buf[idx] = int(ar * inv_ss2 + 0.5)
            buf[idx + 1] = int(ag * inv_ss2 + 0.5)
            buf[idx + 2] = int(ab * inv_ss2 + 0.5)
    return bytes(buf)

def main():
    out_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources")
    os.makedirs(out_dir, exist_ok=True)
    specs = [
        ("Icon.png", 57),
        ("Icon@2x.png", 114),
        ("Icon-Small.png", 29),
        ("Icon-Small@2x.png", 58),
    ]
    for name, sz in specs:
        p = os.path.join(out_dir, name)
        px = render_icon(sz, ss=4)
        write_rgb_png(p, sz, sz, px)
        print(f"Generated {name}: {sz}x{sz} ({os.path.getsize(p)} bytes)")

if __name__ == "__main__":
    main()
