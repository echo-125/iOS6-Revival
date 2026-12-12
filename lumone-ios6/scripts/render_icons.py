#!/usr/bin/env python3
"""Bake crisp @2x / @1x white-alpha PNG icons from Lucide/Material-style SVGs.

Each icon is rendered on a 24x24 viewBox using clean rounded geometry,
rasterised at 4x supersampling via WSL rsvg-convert, and downsampled with
Pillow LANCZOS into Resources/icons/<name>@2x.png (64x64) and <name>.png (32x32).
"""
import io
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
ICONS_DIR = ROOT / "Resources" / "icons"
TMP_DIR = ROOT / ".theos"

# Pure white (#FFFFFF) SVG bodies on a 24x24 viewBox.
# Outline icons use stroke-width="2" round caps/joins; filled glyphs use fill="#FFFFFF".
ICONS = {
    # Navigation / Tab Bar
    "tab_discover": (
        '<circle cx="12" cy="12" r="9.5" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<polygon points="16.2,7.8 14.1,14.1 7.8,16.2 9.9,9.9" fill="#FFFFFF"/>'
        '<circle cx="12" cy="12" r="1.2" fill="#000000" fill-opacity="0"/>'
    ),
    "tab_search": (
        '<circle cx="10.8" cy="10.8" r="6.8" fill="none" stroke="#FFFFFF" stroke-width="2"/>'
        '<path d="M15.8 15.8 L20.5 20.5" fill="none" stroke="#FFFFFF" stroke-width="2.1" stroke-linecap="round"/>'
    ),
    "tab_local": (
        '<rect x="3.5" y="4.5" width="17" height="15" rx="3" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M9.5 14.5 V8.5 L15.5 7.5 V13.5" fill="none" stroke="#FFFFFF" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/>'
        '<circle cx="8" cy="14.8" r="1.7" fill="#FFFFFF"/>'
        '<circle cx="14" cy="13.8" r="1.7" fill="#FFFFFF"/>'
    ),
    "tab_me": (
        '<circle cx="12" cy="8.2" r="3.6" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M5 19.5 C5 15.8 8.1 13.8 12 13.8 C15.9 13.8 19 15.8 19 19.5" fill="none" stroke="#FFFFFF" stroke-width="1.9" stroke-linecap="round"/>'
    ),

    # Transport & Playback Controls
    "play": (
        '<path d="M7.5 5.3 C7.5 4.4 8.5 3.9 9.3 4.3 L19.1 10.7 C19.9 11.2 19.9 12.8 19.1 13.3 L9.3 19.7 C8.5 20.1 7.5 19.6 7.5 18.7 Z" fill="#FFFFFF"/>'
    ),
    "pause": (
        '<rect x="6.5" y="4.8" width="4.2" height="14.4" rx="1.5" fill="#FFFFFF"/>'
        '<rect x="13.3" y="4.8" width="4.2" height="14.4" rx="1.5" fill="#FFFFFF"/>'
    ),
    "next": (
        '<path d="M5.2 5.7 C5.2 4.9 6.1 4.4 6.8 4.9 L15.0 10.9 C15.6 11.4 15.6 12.6 15.0 13.1 L6.8 19.1 C6.1 19.6 5.2 19.1 5.2 18.3 Z" fill="#FFFFFF"/>'
        '<rect x="16.5" y="5.0" width="2.8" height="14.0" rx="1.2" fill="#FFFFFF"/>'
    ),
    "prev": (
        '<rect x="4.7" y="5.0" width="2.8" height="14.0" rx="1.2" fill="#FFFFFF"/>'
        '<path d="M18.8 5.7 C18.8 4.9 17.9 4.4 17.2 4.9 L9.0 10.9 C8.4 11.4 8.4 12.6 9.0 13.1 L17.2 19.1 C17.9 19.6 18.8 19.1 18.8 18.3 Z" fill="#FFFFFF"/>'
    ),
    "repeat": (
        '<path d="M17 2.8 L20.4 6.2 L17 9.6" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M4 11.5 V9.2 C4 7.5 5.4 6.2 7.1 6.2 H20.0" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M7 21.2 L3.6 17.8 L7 14.4" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M20 12.5 V14.8 C20 16.5 18.6 17.8 16.9 17.8 H4.0" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "repeat_one": (
        '<path d="M17 2.8 L20.4 6.2 L17 9.6" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M4 11.5 V9.2 C4 7.5 5.4 6.2 7.1 6.2 H20.0" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M7 21.2 L3.6 17.8 L7 14.4" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M20 12.5 V14.8 C20 16.5 18.6 17.8 16.9 17.8 H4.0" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M11.0 10.1 L12.4 9.0 V15.2" fill="none" stroke="#FFFFFF" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M11.1 15.2 H13.7" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),
    "shuffle": (
        '<path d="M16.8 3.8 L20.4 6.8 L16.8 9.8" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M16.8 14.2 L20.4 17.2 L16.8 20.2" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M3.6 17.2 H7.2 C8.5 17.2 9.7 16.5 10.4 15.4 L14.4 8.6 C15.1 7.5 16.3 6.8 17.6 6.8 H20.0" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M3.6 6.8 H7.2 C8.3 6.8 9.4 7.3 10.1 8.2" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<path d="M13.9 15.8 C14.6 16.7 15.7 17.2 16.8 17.2 H20.0" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),
    "heart": (
        '<path d="M12 20.2 C12 20.2 3.8 15.1 3.8 8.9 C3.8 6.0 6.1 3.8 8.8 3.8 C10.4 3.8 11.4 4.6 12 5.6 C12.6 4.6 13.6 3.8 15.2 3.8 C17.9 3.8 20.2 6.0 20.2 8.9 C20.2 15.1 12 20.2 12 20.2 Z" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "heart_filled": (
        '<path d="M12 20.4 C12 20.4 3.4 15.1 3.4 8.9 C3.4 5.8 5.8 3.5 8.7 3.5 C10.3 3.5 11.4 4.4 12 5.5 C12.6 4.4 13.7 3.5 15.3 3.5 C18.2 3.5 20.6 5.8 20.6 8.9 C20.6 15.1 12 20.4 12 20.4 Z" fill="#FFFFFF"/>'
    ),
    "trash": (
        '<path d="M4.5 6.5 H19.5" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<path d="M9.5 6.5 V4.6 C9.5 4.0 10.0 3.5 10.6 3.5 H13.4 C14.0 3.5 14.5 4.0 14.5 4.6 V6.5" fill="none" stroke="#FFFFFF" stroke-width="1.9" stroke-linecap="round"/>'
        '<path d="M6.4 6.5 L7.4 18.8 C7.5 19.8 8.3 20.5 9.3 20.5 H14.7 C15.7 20.5 16.5 19.8 16.6 18.8 L17.6 6.5" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M10.2 10.5 V16.5 M13.8 10.5 V16.5" fill="none" stroke="#FFFFFF" stroke-width="1.8" stroke-linecap="round"/>'
    ),

    # Player & Navigation Chrome
    "queue": (
        '<path d="M4 6.5 H16 M4 11.5 H16 M4 16.5 H11" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<path d="M15.5 14.0 L20.5 17.0 L15.5 20.0 Z" fill="#FFFFFF"/>'
    ),
    "more": (
        '<circle cx="5.5" cy="12" r="1.8" fill="#FFFFFF"/>'
        '<circle cx="12" cy="12" r="1.8" fill="#FFFFFF"/>'
        '<circle cx="18.5" cy="12" r="1.8" fill="#FFFFFF"/>'
    ),
    "back": (
        '<path d="M15.2 5.2 L8.4 12.0 L15.2 18.8" fill="none" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "chevron_down": (
        '<path d="M5.5 9.0 L12.0 15.5 L18.5 9.0" fill="none" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "close": (
        '<path d="M6.2 6.2 L17.8 17.8 M17.8 6.2 L6.2 17.8" fill="none" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round"/>'
    ),
    "lyrics": (
        '<path d="M4 6.5 H18 M4 11.5 H20 M4 16.5 H14" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),

    # Discover Quick Cards
    "calendar": (
        '<rect x="3.8" y="5.0" width="16.4" height="15.2" rx="2.6" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M3.8 9.6 H20.2" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M8.2 3.0 V6.4 M15.8 3.0 V6.4" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<circle cx="12" cy="14.8" r="1.5" fill="#FFFFFF"/>'
    ),
    "radio": (
        '<circle cx="12" cy="12" r="2.1" fill="#FFFFFF"/>'
        '<path d="M8.5 8.5 A5.0 5.0 0 0 0 8.5 15.5" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<path d="M15.5 8.5 A5.0 5.0 0 0 1 15.5 15.5" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<path d="M5.6 5.6 A9.1 9.1 0 0 0 5.6 18.4" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
        '<path d="M18.4 5.6 A9.1 9.1 0 0 1 18.4 18.4" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),
    "pulse": (
        '<path d="M2.5 12 H6.5 L9.0 5.5 L13.0 18.5 L15.8 10.0 L17.5 12 H21.5" fill="none" stroke="#FFFFFF" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "radar": (
        '<circle cx="12" cy="12" r="8.8" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<circle cx="12" cy="12" r="4.6" fill="none" stroke="#FFFFFF" stroke-width="1.8"/>'
        '<circle cx="12" cy="12" r="1.5" fill="#FFFFFF"/>'
        '<path d="M12 12 L18.2 5.8" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),
    "cloud": (
        '<path d="M7.2 18.5 H17.2 C19.4 18.5 21.0 16.9 21.0 14.8 C21.0 12.9 19.6 11.4 17.8 11.1 C17.2 7.8 14.4 5.5 11.0 5.5 C7.5 5.5 4.8 8.0 4.5 11.4 C3.4 12.1 2.8 13.4 2.8 14.8 C2.8 16.9 4.8 18.5 7.2 18.5 Z" fill="none" stroke="#FFFFFF" stroke-width="1.9" stroke-linejoin="round"/>'
    ),

    # Me / Settings & Utility Icons
    "source": (
        '<rect x="3.5" y="4.2" width="17" height="6.2" rx="1.8" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<rect x="3.5" y="13.6" width="17" height="6.2" rx="1.8" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<circle cx="7.2" cy="7.3" r="1.1" fill="#FFFFFF"/>'
        '<circle cx="7.2" cy="16.7" r="1.1" fill="#FFFFFF"/>'
        '<path d="M11.2 7.3 H16.8 M11.2 16.7 H16.8" fill="none" stroke="#FFFFFF" stroke-width="1.8" stroke-linecap="round"/>'
    ),
    "alarm": (
        '<circle cx="12" cy="12.8" r="7.5" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M12 8.8 V13.0 L15.0 14.8" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M5.2 4.8 L3.2 6.8 M18.8 4.8 L20.8 6.8" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),
    "quality": (
        '<path d="M4 6.5 H20 M4 12 H20 M4 17.5 H20" fill="none" stroke="#FFFFFF" stroke-width="1.9" stroke-linecap="round"/>'
        '<circle cx="9" cy="6.5" r="2.1" fill="#FFFFFF"/>'
        '<circle cx="15" cy="12" r="2.1" fill="#FFFFFF"/>'
        '<circle cx="11" cy="17.5" r="2.1" fill="#FFFFFF"/>'
    ),
    "storage": (
        '<ellipse cx="12" cy="6.4" rx="7.2" ry="2.8" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M4.8 6.4 V17.6 C4.8 19.1 8.0 20.4 12 20.4 C16.0 20.4 19.2 19.1 19.2 17.6 V6.4" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<path d="M4.8 12.0 C4.8 13.5 8.0 14.8 12 14.8 C16.0 14.8 19.2 13.5 19.2 12.0" fill="none" stroke="#FFFFFF" stroke-width="1.8"/>'
    ),
    "info": (
        '<circle cx="12" cy="12" r="8.8" fill="none" stroke="#FFFFFF" stroke-width="1.9"/>'
        '<circle cx="12" cy="8.2" r="1.2" fill="#FFFFFF"/>'
        '<path d="M12 11.4 V16.4" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round"/>'
    ),
    "scan": (
        '<path d="M4.2 8.2 V5.6 C4.2 4.8 4.8 4.2 5.6 4.2 H8.2" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M15.8 4.2 H18.4 C19.2 4.2 19.8 4.8 19.8 5.6 V8.2" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M4.2 15.8 V18.4 C4.2 19.2 4.8 19.8 5.6 19.8 H8.2" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M15.8 19.8 H18.4 C19.2 19.8 19.8 19.2 19.8 18.4 V15.8" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M5.5 12 H18.5" fill="none" stroke="#FFFFFF" stroke-width="1.9" stroke-linecap="round"/>'
    ),
    "plus": (
        '<path d="M5.2 12 H18.8 M12 5.2 V18.8" fill="none" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round"/>'
    ),
    "minus": (
        '<path d="M5.2 12 H18.8" fill="none" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round"/>'
    ),
    "note": (
        '<path d="M9.5 16.5 V6.8 L18.0 5.0 V14.7" fill="none" stroke="#FFFFFF" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>'
        '<circle cx="7.4" cy="17.0" r="2.4" fill="#FFFFFF"/>'
        '<circle cx="15.9" cy="15.2" r="2.4" fill="#FFFFFF"/>'
    ),
}


def render_svg_to_png(body: str, out_2x_px: int = 64) -> Image.Image:
    ss = 4
    hi = out_2x_px * ss
    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" '
        f'viewBox="0 0 24 24">{body}</svg>'
    )
    TMP_DIR.mkdir(parents=True, exist_ok=True)
    tmp_svg = TMP_DIR / "_tmp_icon_bake.svg"
    tmp_svg.write_text(svg, encoding="utf-8")
    wsl_svg = f"/mnt/d/workspace/agent/ios6/lumone-ios6/.theos/{tmp_svg.name}"
    try:
        proc = subprocess.run(
            [
                "wsl", "-d", "Ubuntu-26.04-LTS", "--",
                "rsvg-convert", "-w", str(hi), "-h", str(hi), "-f", "png", wsl_svg,
            ],
            capture_output=True,
            check=True,
        )
        hi_img = Image.open(io.BytesIO(proc.stdout)).convert("RGBA")
        return hi_img.resize((out_2x_px, out_2x_px), Image.Resampling.LANCZOS)
    finally:
        if tmp_svg.exists():
            tmp_svg.unlink()


def main() -> None:
    ICONS_DIR.mkdir(parents=True, exist_ok=True)
    TMP_DIR.mkdir(parents=True, exist_ok=True)

    names = sorted(ICONS.keys())
    cols = 6
    rows = (len(names) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * 96, rows * 96), (11, 12, 15))
    draw = ImageDraw.Draw(sheet)

    for idx, name in enumerate(names):
        img2x = render_svg_to_png(ICONS[name], out_2x_px=64)
        img1x = img2x.resize((32, 32), Image.Resampling.LANCZOS)
        p2x = ICONS_DIR / f"ic_{name}@2x.png"
        p1x = ICONS_DIR / f"ic_{name}.png"
        img2x.save(p2x, format="PNG", optimize=True)
        img1x.save(p1x, format="PNG", optimize=True)

        # Preview tinted in Lumone amber (#F2B43B) on dark canvas
        amber = Image.new("RGBA", img2x.size, (242, 180, 59, 255))
        tinted = Image.new("RGBA", img2x.size, (0, 0, 0, 0))
        tinted.paste(amber, (0, 0), img2x.split()[3])
        col, row = idx % cols, idx // cols
        cx, cy = col * 96 + 16, row * 96 + 10
        sheet.paste(tinted, (cx, cy), tinted)
        draw.text((col * 96 + 8, row * 96 + 78), name[:12], fill=(142, 149, 165))
        print(f"baked ic_{name}@2x.png ({p2x.stat().st_size}B)")

    preview = TMP_DIR / "icons_preview.png"
    sheet.save(preview, format="PNG")
    print(f"preview saved -> {preview}")


if __name__ == "__main__":
    main()
