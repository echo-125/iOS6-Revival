#!/usr/bin/env python3
"""Render iOS 6 glossy rounded-gradient 3x2 grid badges from Phosphor Filled SVGs."""
import io
import subprocess
import urllib.request
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

RES_DIR = Path(__file__).resolve().parents[1] / "Resources"
PREVIEW_DIR = Path(__file__).resolve().parents[1] / ".theos"

PHOSPHOR_BASE = "https://unpkg.com/@phosphor-icons/core@2.1.1/assets/fill"

BADGE_SPECS = [
    {
        "name": "grid_daily",
        "svg": None,  # Custom high-craft iOS-style calendar frame (dynamic date overlaid in ObjC)
        "top": (244, 94, 84),
        "bottom": (196, 39, 32),
    },
    {
        "name": "grid_fm",
        "svg": "radio-fill.svg",
        "top": (246, 158, 56),
        "bottom": (212, 102, 20),
    },
    {
        "name": "grid_heartbeat",
        "svg": "heartbeat-fill.svg",
        "top": (240, 96, 145),
        "bottom": (194, 45, 99),
    },
    {
        "name": "grid_cloud",
        "svg": "cloud-fill.svg",
        "top": (78, 165, 248),
        "bottom": (30, 100, 200),
    },
    {
        "name": "grid_radar",
        "svg": "broadcast-fill.svg",
        "top": (56, 200, 126),
        "bottom": (24, 142, 78),
    },
    {
        "name": "grid_local",
        "svg": "headphones-fill.svg",
        "top": (172, 102, 220),
        "bottom": (114, 50, 166),
    },
]


def fetch_white_svg_png(svg_name: str, glyph_px: int) -> Image.Image:
    url = f"{PHOSPHOR_BASE}/{svg_name}"
    raw = urllib.request.urlopen(url, timeout=15).read().decode("utf-8")
    if 'fill="currentColor"' in raw:
        white_svg = raw.replace('fill="currentColor"', 'fill="#FFFFFF"')
    elif "fill=" not in raw.split(">", 1)[0]:
        white_svg = raw.replace("<svg ", '<svg fill="#FFFFFF" ', 1)
    else:
        white_svg = raw
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    tmp_svg = PREVIEW_DIR / "_tmp_icon.svg"
    tmp_svg.write_text(white_svg, encoding="utf-8")
    wsl_svg = f"/mnt/d/workspace/agent/kumone/kumone-ios6/.theos/{tmp_svg.name}"
    try:
        proc = subprocess.run(
            [
                "wsl",
                "-d",
                "Ubuntu-26.04-LTS",
                "--",
                "rsvg-convert",
                "-w",
                str(glyph_px),
                "-h",
                str(glyph_px),
                "-f",
                "png",
                wsl_svg,
            ],
            capture_output=True,
            check=True,
        )
        return Image.open(io.BytesIO(proc.stdout)).convert("RGBA")
    finally:
        if tmp_svg.exists():
            tmp_svg.unlink()


def build_daily_calendar_glyph(glyph_px: int) -> Image.Image:
    """Crisp translucent-header iOS calendar sheet centered inside glyph_px box (date drawn in ObjC)."""
    s = 4
    w = glyph_px * s
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # Outer calendar card
    left, top, right, bottom = int(0.14 * w), int(0.18 * w), int(0.86 * w), int(0.88 * w)
    rad = int(0.10 * w)
    stroke = max(4, int(0.075 * w))

    # Solid white rounded frame with crisp hollow interior via punch-out
    d.rounded_rectangle((left, top, right, bottom), radius=rad, outline=(255, 255, 255, 255), width=stroke)
    # Top calendar bar + binder pegs
    bar_h = int(0.20 * w)
    d.rounded_rectangle((left, top, right, top + bar_h), radius=rad, fill=(255, 255, 255, 255))
    d.rectangle((left, top + rad, right, top + bar_h), fill=(255, 255, 255, 255))

    peg_w = max(4, int(0.08 * w))
    peg_top = int(0.08 * w)
    peg_bot = int(0.24 * w)
    for px in (int(0.32 * w), int(0.68 * w)):
        d.rounded_rectangle(
            (px - peg_w // 2, peg_top, px + peg_w // 2, peg_bot),
            radius=peg_w // 2,
            fill=(255, 255, 255, 255),
        )
    return img.resize((glyph_px, glyph_px), Image.Resampling.LANCZOS)


def make_vertical_gradient(size: int, top_rgb: tuple, bot_rgb: tuple) -> Image.Image:
    grad = Image.new("RGBA", (size, size))
    px = grad.load()
    for y in range(size):
        t = y / max(1, size - 1)
        # Gentle ease curve for richer Apple iOS 6 look
        t_curved = t * 0.88 + (t * t) * 0.12
        r = int(round(top_rgb[0] + (bot_rgb[0] - top_rgb[0]) * t_curved))
        g = int(round(top_rgb[1] + (bot_rgb[1] - top_rgb[1]) * t_curved))
        b = int(round(top_rgb[2] + (bot_rgb[2] - top_rgb[2]) * t_curved))
        for x in range(size):
            px[x, y] = (r, g, b, 255)
    return grad


def render_badge(spec: dict, pt_size: int = 48, scale: int = 2) -> Image.Image:
    out_px = pt_size * scale
    ss = 4  # supersample factor on top of output px
    hi = out_px * ss

    # Tile margin for subtle drop shadow so halo fades cleanly to #FFFFFF inside box
    box_l, box_t = ss * 2, ss
    box_r, box_b = hi - ss * 2 - 1, hi - ss * 3 - 1
    rad = int(10.0 * scale * ss)

    # 1. White opaque canvas
    canvas = Image.new("RGBA", (hi, hi), (255, 255, 255, 255))

    # 2. Subtle bottom drop shadow
    shadow_layer = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow_layer)
    sd.rounded_rectangle(
        (box_l, box_t + scale * ss, box_r, box_b + scale * ss),
        radius=rad,
        fill=(182, 192, 206, 170),
    )
    shadow_layer = shadow_layer.filter(ImageFilter.GaussianBlur(radius=1.2 * scale * ss))
    canvas = Image.alpha_composite(canvas, shadow_layer)

    # 3. Rounded gradient badge mask
    mask = Image.new("L", (hi, hi), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle((box_l, box_t, box_r, box_b), radius=rad, fill=255)

    grad = make_vertical_gradient(hi, spec["top"], spec["bottom"])
    badge = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    badge.paste(grad, (0, 0), mask)

    # 4. Subtle top iOS 6 soft gloss highlight (curved top arc, very refined)
    gloss = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    gd = ImageDraw.Draw(gloss)
    gd.ellipse(
        (box_l - hi * 0.25, box_t - hi * 0.55, box_r + hi * 0.25, box_t + hi * 0.44),
        fill=(255, 255, 255, 36),
    )
    gloss_clipped = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    gloss_clipped.paste(gloss, (0, 0), mask)
    badge = Image.alpha_composite(badge, gloss_clipped)

    # 5. Subtle inner 1px top highlight + 1px bottom bevel border
    rim = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rim)
    rd.rounded_rectangle(
        (box_l, box_t, box_r, box_b),
        radius=rad,
        outline=(0, 0, 0, 38),
        width=max(2, ss),
    )
    rd.rounded_rectangle(
        (box_l + ss, box_t + ss, box_r - ss, box_b - ss),
        radius=max(4, rad - ss),
        outline=(255, 255, 255, 72),
        width=max(2, ss),
    )
    badge = Image.alpha_composite(badge, rim)
    canvas = Image.alpha_composite(canvas, badge)

    # 6. Center crisp white vector glyph (~22pt inside 38pt badge -> 58% of badge)
    glyph_px = int((box_b - box_t) * 0.58)
    if spec["svg"] is not None:
        glyph = fetch_white_svg_png(spec["svg"], glyph_px)
    else:
        glyph = build_daily_calendar_glyph(glyph_px)

    gx = (box_l + box_r - glyph_px) // 2
    gy = (box_t + box_b - glyph_px) // 2

    # Etched glyph drop shadow (dark 24% 1pt below)
    g_alpha = glyph.split()[3]
    g_shadow = Image.new("RGBA", (glyph_px, glyph_px), (0, 0, 0, 62))
    g_shadow.putalpha(ImageChops.multiply(g_alpha, Image.new("L", (glyph_px, glyph_px), 62)))
    canvas.alpha_composite(g_shadow, (gx, gy + max(2, ss)))
    canvas.alpha_composite(glyph, (gx, gy))

    final_img = canvas.resize((out_px, out_px), Image.Resampling.LANCZOS).convert("RGB")
    return final_img


def main() -> None:
    RES_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)

    # Generate @2x (96x96) and @1x (48x48) PNGs + preview contact sheet
    sheet = Image.new("RGB", (400, 260), (255, 255, 255))
    sd = ImageDraw.Draw(sheet)
    labels = ["Daily", "FM", "Heartbeat", "Cloud", "Radar", "Local"]

    for idx, spec in enumerate(BADGE_SPECS):
        img2x = render_badge(spec, pt_size=48, scale=2)
        img1x = img2x.resize((48, 48), Image.Resampling.LANCZOS)

        p2x = RES_DIR / f"{spec['name']}@2x.png"
        p1x = RES_DIR / f"{spec['name']}.png"
        img2x.save(p2x, format="PNG", optimize=True)
        img1x.save(p1x, format="PNG", optimize=True)
        print(f"wrote {p2x.name} ({p2x.stat().st_size}B) and {p1x.name} ({p1x.stat().st_size}B)")

        col, row = idx % 3, idx // 3
        cx, cy = 24 + col * 124, 16 + row * 120
        sheet.paste(img2x, (cx, cy))
        sd.text((cx + 16, cy + 100), labels[idx], fill=(46, 52, 64))

    preview_path = PREVIEW_DIR / "badge_preview.png"
    sheet.save(preview_path, format="PNG")
    print(f"wrote preview {preview_path}")


if __name__ == "__main__":
    main()
