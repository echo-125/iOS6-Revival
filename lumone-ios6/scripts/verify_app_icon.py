"""Verify the baked icons survive SpringBoard's own rounded mask.

Simulates the iOS 6 home-screen clip (rounded rect, ~17.5% of the icon side)
and checks that every visible pixel is opaque artwork rather than the
transparent padding or a bright rim the mask would expose.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]

# iOS 6 icon mask radius, as a fraction of the icon side. Apple's home-screen
# rounded rect measures close to 17.5%; anything more rounded than this in the
# artwork itself is what caused the crescent artefacts.
MASK_RADIUS_FRAC = 0.175


def masked(img: Image.Image, scale: int = 8) -> Image.Image:
    """Return the icon as SpringBoard would show it, on a neutral background."""
    big = img.convert("RGB").resize((img.width * scale, img.height * scale), Image.NEAREST)
    side = big.width
    r = int(round(side * MASK_RADIUS_FRAC))
    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, side - 1, side - 1], radius=r, fill=255)
    # Light grey stands in for a wallpaper so any hole is obvious.
    bg = Image.new("RGB", (side, side), (200, 200, 200))
    bg.paste(big, (0, 0), mask)
    return bg


def check(path: Path) -> bool:
    img = Image.open(path).convert("RGB")
    a = np.asarray(img).astype(np.int32)

    side = img.width
    r = int(round(side * MASK_RADIUS_FRAC))
    yy, xx = np.mgrid[0:side, 0:side]
    # Rounded-rect signed distance, in pixels.
    cx = np.clip(xx, r, side - 1 - r)
    cy = np.clip(yy, r, side - 1 - r)
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
    inside = dist <= r - 0.5

    vis = a[inside]
    n = vis.shape[0]
    # A neutral grey fill (the padding colour) is the failure mode. The glyph is
    # white and has R,G,B all high, so require *mid-tone* grey specifically:
    # bright (>=200 on every channel) is the glyph, not padding.
    neutral = (np.abs(vis[:, 0] - vis[:, 1]) < 12) & (np.abs(vis[:, 1] - vis[:, 2]) < 12)
    bright = (vis[:, 0] >= 200) & (vis[:, 1] >= 200) & (vis[:, 2] >= 200)
    padding = neutral & ~bright
    padding_frac = float(padding.sum()) / n

    # Also require the artwork to actually be red where it should be.
    reddish = (vis[:, 0] > 150) & (vis[:, 0] - vis[:, 1] > 60)
    red_frac = float(reddish.sum()) / n

    # Corner sample: just inside the mask's arc at each corner.
    corners = []
    for (sx, sy) in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        px = int(side / 2 + sx * (side / 2 - r * 0.28))
        py = int(side / 2 + sy * (side / 2 - r * 0.28))
        corners.append(a[py, px])
    darkest = min(int(c[0]) for c in corners)

    print(f"{path.name:18s} {side}x{side}  padding={padding_frac * 100:.2f}%  "
          f"red={red_frac * 100:.1f}%  corner_min_R={darkest}")
    for c in corners:
        print(f"    corner rgb={tuple(int(v) for v in c)}")

    ok = padding_frac < 0.001 and red_frac > 0.85 and darkest > 150
    if not ok:
        print(f"  FAIL: mask would expose padding on {path.name}", file=sys.stderr)
    return ok


def main() -> int:
    files = ["Icon@2x.png", "Icon.png", "Icon-Small@2x.png", "Icon-Small.png"]
    all_ok = True
    for name in files:
        p = ROOT / "Resources" / name
        if not p.is_file():
            print(f"missing {p}", file=sys.stderr)
            return 1
        all_ok &= check(p)

    # Write a human-viewable preview of the 114px icon under the mask.
    preview = masked(Image.open(ROOT / "Resources" / "Icon@2x.png"), scale=6)
    out = ROOT / ".theos" / "icon-preview" / "app-icon-masked-preview.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    preview.save(out)
    print(f"\npreview written: {out.relative_to(ROOT)} ({preview.width}x{preview.height})")
    print("RESULT:", "PASS" if all_ok else "FAIL")
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
