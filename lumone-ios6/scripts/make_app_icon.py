#!/usr/bin/env python3
"""Bake the released Lumone app icon from the 2048px master into iOS 6 icon sizes.

Why this script exists
----------------------
The master artwork is a 2048x2048 RGBA square whose *body* is a pre-rounded
red card (corner radius ~26% of its own width) sitting on transparent padding,
with a soft drop shadow underneath. Two properties of that file are wrong for
an iOS 6 home-screen icon:

1. **The OS applies its own mask.** SpringBoard clips every app icon to a
   rounded rect of roughly 17.5% radius. A body already rounded to 26% is
   *more* rounded than the mask, so the crescent between the two radii would be
   cut out of the artwork and show the wallpaper through it — a black notch at
   all four corners.

2. **The transparent margin has garbage RGB.** Outside the body the alpha is 0
   but the colour channels still hold values like (139,140,133). Anything that
   samples or premultiplies that fringe (icon caches, the App Store view, a
   re-encode) bleeds a grey halo around the icon.

So the master is rebuilt as a **fully opaque, square, unmasked** bitmap: the
body's own colours are extended row-by-row into the transparent padding and
into the corners, then the whole square is downsampled. SpringBoard rounds it,
the corners carry real artwork instead of wallpaper, and there is no alpha
fringe left to bleed.

Run:  python scripts/make_app_icon.py [master.webp]
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "Resources"

DEFAULT_MASTER = Path(
    r"D:\Document\.dsh\attachments\v1\objects\a5"
    r"\a59ae37ba596fbe4c5dbbadae6676dd1b7cf267379aab3e34499c41e73d2d9ea"
)

# Alpha at or above this is considered "solid body". The master's body is fully
# opaque and its anti-aliased rim sits well below this, so 250 isolates the card
# without catching the soft shadow.
SOLID_ALPHA = 250


def load_master(path: Path) -> np.ndarray:
    """Master as float RGBA, straight (non-premultiplied) alpha."""
    with Image.open(path) as im:
        if im.mode != "RGBA":
            im = im.convert("RGBA")
        return np.asarray(im).astype(np.float64)


def body_box(alpha: np.ndarray) -> tuple[int, int, int, int]:
    ys, xs = np.where(alpha >= SOLID_ALPHA)
    if len(xs) == 0:
        raise SystemExit("master has no opaque body")
    return int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())


def square_off(arr: np.ndarray) -> np.ndarray:
    """Rebuild the card face as a full-bleed square, keeping the glyph.

    Measurements on the master (1648px body) drive the approach:

    * The face is a **vertical-only** gradient. Sampling left band / centre /
      right band on the same row gives values within a few units of each other,
      so there is no horizontal shading worth preserving.
    * The edges carry a ~22px dark bevel and a thin bright gloss line near the
      top. Those are what a "copy the edge colour outwards" fill propagates into
      the corners, producing the crescent artefacts of the first attempts.
    * The body is pre-rounded to ~26%, while SpringBoard's mask is ~17.5%. The
      artwork's own rounded outline must therefore be discarded entirely, not
      merely padded around.

    So: average the non-glyph face pixels of each row into one colour, paint the
    whole row with it, then stamp the original glyph pixels back on top.
    """
    alpha = arr[:, :, 3]
    x0, y0, x1, y1 = body_box(alpha)

    crop_rgb = arr[y0:y1 + 1, x0:x1 + 1, :3]
    crop_a = alpha[y0:y1 + 1, x0:x1 + 1]
    h, w = crop_a.shape

    # The glyph is a near-white stroke; exclude it when averaging the face.
    glyph = ((crop_rgb[:, :, 0] > 235) & (crop_rgb[:, :, 1] > 190) &
             (crop_rgb[:, :, 2] > 190) & (crop_a >= SOLID_ALPHA))
    face = (crop_a >= SOLID_ALPHA) & ~glyph

    out = np.empty((h, w, 3), dtype=np.float64)
    colours = np.empty((h, 3), dtype=np.float64)
    previous = None
    for y in range(h):
        idx = np.where(face[y])[0]
        if len(idx) >= 8:
            # Trim the bevel before averaging: the outermost pixels of the row
            # are the dark rim, and including them would darken the gradient.
            pad = max(2, int(round(0.020 * w)))
            core = idx[(idx >= idx.min() + pad) & (idx <= idx.max() - pad)]
            if len(core) < 4:
                core = idx
            colour = crop_rgb[y, core].mean(axis=0)
            previous = colour
        else:
            # Rows fully inside the glyph (or the extreme corners) continue the
            # neighbouring row's colour, which keeps the gradient monotonic.
            colour = previous if previous is not None else np.array([220.0, 88.0, 75.0])
        colours[y] = colour

    # Smooth the per-row gradient vertically. The master's gloss band has a hard
    # horizontal edge where it fades out; averaging row by row faithfully copied
    # that step, and at icon size it reads as a diagonal scratch across the top
    # corners. A short box filter removes the step while keeping the overall
    # top-to-bottom fall-off.
    k = max(3, int(round(0.020 * h)) | 1)   # odd kernel, ~2% of the height
    kernel = np.ones(k, dtype=np.float64) / k
    padded = np.pad(colours, ((k // 2, k // 2), (0, 0)), mode="edge")
    for c in range(3):
        colours[:, c] = np.convolve(padded[:, c], kernel, mode="valid")

    out[:, :, :] = colours[:, None, :]

    # Stamp the glyph back at its original position and colour.
    out[glyph] = crop_rgb[glyph]

    return out


def compose(master: np.ndarray) -> Image.Image:
    """Body face with the bevel ring repainted, returned as an opaque square."""
    flat = square_off(master)
    # square_off already crops to the body, so the master's own alpha no longer
    # describes the same pixel grid. Everything inside the crop was solid, so
    # the result is used directly and forced fully opaque.
    merged = np.clip(flat, 0, 255).astype(np.uint8)
    return Image.fromarray(merged, mode="RGB")


def save_icons(canvas: Image.Image) -> list[tuple[Path, tuple[int, int]]]:
    """Downsample the square master to every icon size iOS 6 may ask for."""
    # 114 (@2x home screen) is downsampled from the full master; the rest come
    # from that 114 so every size shares one resampling path (no per-size drift).
    big = canvas.resize((114, 114), Image.LANCZOS)
    targets = [
        (RES / "Icon@2x.png", 114),
        (RES / "Icon.png", 57),
        (RES / "Icon-Small@2x.png", 58),   # Spotlight / Settings, Retina
        (RES / "Icon-Small.png", 29),      # Spotlight / Settings, 1x
    ]
    written = []
    for path, size in targets:
        img = big if size == 114 else big.resize((size, size), Image.LANCZOS)
        img = img.convert("RGB")
        img.save(path, format="PNG", optimize=True)
        written.append((path, img.size))
    return written


def main() -> int:
    master_path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_MASTER
    if not master_path.is_file():
        print(f"master not found: {master_path}", file=sys.stderr)
        return 1

    master = load_master(master_path)
    print(f"master: {master_path.name} {master.shape[1]}x{master.shape[0]}")
    x0, y0, x1, y1 = body_box(master[:, :, 3])
    print(f"body bbox: x {x0}..{x1}  y {y0}..{y1}  ({x1 - x0 + 1}x{y1 - y0 + 1})")

    canvas = compose(master)
    written = save_icons(canvas)

    for path, size in written:
        with Image.open(path) as im:
            a = np.asarray(im.convert("RGBA"))
            opaque = bool((a[:, :, 3] == 255).all())
            print(f"  {path.relative_to(ROOT)}  {im.size[0]}x{im.size[1]} "
                  f"{im.mode}  opaque={opaque}  {path.stat().st_size} B")
            if not opaque:
                print("    ERROR: icon still carries transparency", file=sys.stderr)
                return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
