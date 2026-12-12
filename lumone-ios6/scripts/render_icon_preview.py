"""Render the icon as SpringBoard will show it, plus edge-case diagnostics.

Produces .theos/icon-preview/app-icon-preview.png (gitignored build scratch): the
masked icon at 3 zoom levels on a home-screen-like background, so the corners and
edges can be judged directly. The evidence/ archive is no longer shipped, so
previews land in .theos/ like every other build artefact.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "Resources"
OUT = ROOT / ".theos" / "icon-preview" / "app-icon-preview.png"

MASK_RADIUS_FRAC = 0.175
WALLPAPER = (94, 108, 124)   # muted slate, so red edges must read cleanly


def masked(icon: Image.Image, side: int) -> Image.Image:
    src = icon.convert("RGB").resize((side, side), Image.LANCZOS)
    r = int(round(side * MASK_RADIUS_FRAC))
    mask = Image.new("L", (side, side), 0)
    # Supersample the mask so its edge is smooth like the OS's own clip.
    ss = 4
    big = Image.new("L", (side * ss, side * ss), 0)
    ImageDraw.Draw(big).rounded_rectangle(
        [0, 0, side * ss - 1, side * ss - 1], radius=r * ss, fill=255)
    mask = big.resize((side, side), Image.LANCZOS)
    out = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    out.paste(src, (0, 0), mask)
    return out


def report(icon: Image.Image, label: str) -> None:
    a = np.asarray(icon.convert("RGB")).astype(np.int32)
    side = icon.width
    r = int(round(side * MASK_RADIUS_FRAC))
    yy, xx = np.mgrid[0:side, 0:side]
    cx = np.clip(xx, r, side - 1 - r)
    cy = np.clip(yy, r, side - 1 - r)
    inside = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) <= r - 0.5
    vis = a[inside]
    neutral = (np.abs(vis[:, 0] - vis[:, 1]) < 12) & (np.abs(vis[:, 1] - vis[:, 2]) < 12)
    bright = vis.min(axis=1) >= 200
    print(f"{label:12s} {side}px  padding_px={(neutral & ~bright).sum()}")


def main() -> int:
    icon = Image.open(RES / "Icon@2x.png")
    report(icon, "Icon@2x")

    sizes = [114, 57, 29]
    pad = 26
    total_w = sum(sizes) + pad * (len(sizes) + 1)
    total_h = max(sizes) + pad * 2 + 26
    canvas = Image.new("RGB", (total_w, total_h), WALLPAPER)
    draw = ImageDraw.Draw(canvas)

    x = pad
    for s in sizes:
        m = masked(icon, s)
        canvas.paste(m, (x, pad), m)
        draw.text((x, pad + s + 6), f"{s}px", fill=(235, 235, 235))
        x += s + pad

    # Zoomed corner inspection panel: 4x blow-up of the top-left quadrant.
    zoom = 220
    z = masked(icon, zoom)
    zc = z.crop((0, 0, zoom // 2, zoom // 2)).resize((200, 200), Image.NEAREST)
    canvas.paste(zc, (pad, pad + max(sizes) + 26), zc)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUT)
    print(f"written {OUT.relative_to(ROOT)} {canvas.width}x{canvas.height}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
