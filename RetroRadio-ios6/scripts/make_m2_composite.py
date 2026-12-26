#!/usr/bin/env python3
"""Build 5x2 composite overview (evidence/M2/m2_ui_composite.png) from 10 640x960 M2 device shots."""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
RR_ROOT = os.path.dirname(SCRIPT_DIR)
M2_DIR = os.path.join(RR_ROOT, "evidence", "M2")
SHOT_DIR = os.path.join(M2_DIR, "screenshots")
OUT_PATH = os.path.join(M2_DIR, "m2_ui_composite.png")

ITEMS = [
    ("retroradio_shot_m2_01_map_china.png", "01 首页地图 · 中国全景+播放信标"),
    ("retroradio_shot_m2_02_map_china_gd_expanded.png", "02 华南广东高亮 · 抽屉展开态"),
    ("retroradio_shot_m2_03_map_world.png", "03 世界地图 · 6 大洲全景"),
    ("retroradio_shot_m2_04_map_world_europe_play.png", "04 世界放大欧洲 · 外台播放中"),
    ("retroradio_shot_m2_05_blindbox_cassette.png", "05 卡带盲盒 · 高清封面+抽一盘"),
    ("retroradio_shot_m2_06_list_secondary_minibar.png", "06 二级目录页 · MiniBar贴底 y=434"),
    ("retroradio_shot_m2_07_settings_secondary_minibar.png", "07 二级设置页 · MiniBar贴底 y=434"),
    ("retroradio_shot_m2_08_nowplaying_dial_playing.png", "08 竖屏播放页 · 胡桃木电波滚轮"),
    ("retroradio_shot_m2_09_nowplaying_cover_flip.png", "09 竖屏翻面 · 292×168 封面卡"),
    ("retroradio_shot_m2_10_nowplaying_dial_loading.png", "10 竖屏加载态 · 寻台扫描+菊花"),
]

# Also copy raw shots to friendly M2 names if present
RENAMES = {
    "retroradio_shot_m2_01_map_china.png": "01_map_china.png",
    "retroradio_shot_m2_02_map_china_gd_expanded.png": "02_map_china_gd_expanded.png",
    "retroradio_shot_m2_03_map_world.png": "03_map_world.png",
    "retroradio_shot_m2_04_map_world_europe_play.png": "04_map_world_europe_play.png",
    "retroradio_shot_m2_05_blindbox_cassette.png": "05_blindbox_cassette.png",
    "retroradio_shot_m2_06_list_secondary_minibar.png": "06_list_secondary_minibar.png",
    "retroradio_shot_m2_07_settings_secondary_minibar.png": "07_settings_secondary_minibar.png",
    "retroradio_shot_m2_08_nowplaying_dial_playing.png": "08_nowplaying_dial_playing.png",
    "retroradio_shot_m2_09_nowplaying_cover_flip.png": "09_nowplaying_cover_flip.png",
    "retroradio_shot_m2_10_nowplaying_dial_loading.png": "10_nowplaying_dial_loading.png",
}


def load_font(size):
    for fp in (
        r"C:\Windows\Fonts\msyhbd.ttc",
        r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\simhei.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    ):
        if os.path.isfile(fp):
            return ImageFont.truetype(fp, size)
    return ImageFont.load_default()


def main():
    cell_w, cell_h = 320, 480
    cols, rows = 5, 2
    gap, cap_h, header_h, pad = 16, 30, 56, 20
    canvas_w = pad * 2 + cols * cell_w + (cols - 1) * gap
    canvas_h = header_h + rows * (cell_h + cap_h) + (rows - 1) * gap + pad

    canvas = Image.new("RGB", (canvas_w, canvas_h), (14, 18, 26))
    draw = ImageDraw.Draw(canvas)
    f_title = load_font(22)
    f_cap = load_font(13)

    draw.text((pad, 16), "RetroRadio v1.2.0 M2 · iPhone 4s (iOS 6.1.3) 真机 10 屏总览", fill=(238, 198, 108), font=f_title)

    missing = []
    for idx, (fname, caption) in enumerate(ITEMS):
        src = os.path.join(SHOT_DIR, fname)
        if not os.path.isfile(src):
            missing.append(fname)
            continue
        # Copy friendly name
        alias = os.path.join(SHOT_DIR, RENAMES[fname])
        im = Image.open(src).convert("RGB")
        im.save(alias, "PNG")
        thumb = im.resize((cell_w, cell_h), Image.LANCZOS)
        r = idx // cols
        c = idx % cols
        x = pad + c * (cell_w + gap)
        y = header_h + r * (cell_h + cap_h + gap)
        draw.rectangle([x - 1, y - 1, x + cell_w, y + cell_h], outline=(104, 128, 154), width=1)
        canvas.paste(thumb, (x, y))
        draw.text((x + 2, y + cell_h + 6), caption, fill=(214, 224, 236), font=f_cap)

    if missing:
        print(f"WARNING: missing screenshots: {missing}", file=sys.stderr)
        return 1

    canvas.save(OUT_PATH, "PNG", optimize=True)
    print(f"Wrote {OUT_PATH} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(OUT_PATH):,} B)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
