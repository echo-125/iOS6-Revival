#!/usr/bin/env python3
"""Build v1.2.1 acceptance composites from iPhone 4s 640x960 / 960x640 shots.

Outputs:
  - evidence/v1.2.1/sheet_3states_composite.png  (3x1 sheet detent comparison)
  - evidence/v1.2.1/v121_ui_composite.png        (5x2 portrait 10-screen overview)
  - evidence/v1.2.1/landscape_skins_composite.png (2x2 landscape 4-skin overview)
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
RR_ROOT = os.path.dirname(SCRIPT_DIR)
OUT_DIR = os.path.join(RR_ROOT, "evidence", "v1.2.1")
SHOT_DIR = os.path.join(OUT_DIR, "screenshots")

SHEET_ITEMS = [
    ("retroradio_shot_v121_sheet_01_min.png", "sheet_01_min.png", "01 最小化 · 287pt 全幅中国地图"),
    ("retroradio_shot_v121_sheet_02_half.png", "sheet_02_half.png", "02 半展开 · 165pt 广东居中 + 2行"),
    ("retroradio_shot_v121_sheet_03_full.png", "sheet_03_full.png", "03 全展开 · 28pt 顶露边 + ~5行"),
]

PORTRAIT_ITEMS = [
    ("retroradio_shot_m2_01_map_china.png", "01_map_china.png", "01 首页地图 · 320×321 全幅+最小化"),
    ("retroradio_shot_m2_02_map_china_gd_expanded.png", "02_map_china_gd_expanded.png", "02 华南放大 · 广东居中半展开"),
    ("retroradio_shot_m2_03_map_world.png", "03_map_world.png", "03 世界地图 · Robinson 全幅"),
    ("retroradio_shot_m2_04_map_world_europe_play.png", "04_map_world_europe_play.png", "04 欧洲放大 · 6国真实地理分布"),
    ("retroradio_shot_m2_05_blindbox_cassette.png", "05_blindbox_cassette.png", "05 卡带盲盒 · 高清封面+抽一盘"),
    ("retroradio_shot_m2_06_list_secondary_minibar.png", "06_list_secondary_minibar.png", "06 二级目录页 · MiniBar贴底"),
    ("retroradio_shot_m2_07_settings_secondary_minibar.png", "07_settings_secondary_minibar.png", "07 二级设置页 · MiniBar贴底"),
    ("retroradio_shot_m2_08_nowplaying_dial_playing.png", "08_nowplaying_dial_playing.png", "08 竖屏播放页 · 曲名/滚轮正常"),
    ("retroradio_shot_m2_09_nowplaying_cover_flip.png", "09_nowplaying_cover_flip.png", "09 竖屏翻面 · 速率平滑非0.0"),
    ("retroradio_shot_m2_10_nowplaying_dial_loading.png", "10_nowplaying_dial_loading.png", "10 竖屏加载态 · 寻台扫描+菊花"),
]

LANDSCAPE_ITEMS = [
    ("retroradio_shot_land_01_marantz.png", "01 马兰士蓝光 · Marantz 风格"),
    ("retroradio_shot_land_02_walnut.png", "02 胡桃木胆机 · Walnut Tube"),
    ("retroradio_shot_land_03_braun.png", "03 博朗极简 · 曲名尾部省略号修复"),
    ("retroradio_shot_land_04_shortwave.png", "04 短波军工 · Shortwave LCD"),
]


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


def build_grid(title, items, cols, rows, cell_w, cell_h, out_name, save_aliases=False):
    gap, cap_h, header_h, pad = 18, 30, 56, 20
    canvas_w = pad * 2 + cols * cell_w + (cols - 1) * gap
    canvas_h = header_h + rows * (cell_h + cap_h) + (rows - 1) * gap + pad

    canvas = Image.new("RGB", (canvas_w, canvas_h), (14, 18, 26))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 16), title, fill=(238, 198, 108), font=load_font(22))

    missing = []
    f_cap = load_font(13)
    for idx, entry in enumerate(items):
        if save_aliases:
            raw_name, alias_name, caption = entry
        else:
            raw_name, caption = entry
            alias_name = None
        src = os.path.join(SHOT_DIR, raw_name)
        if not os.path.isfile(src):
            missing.append(raw_name)
            continue
        im = Image.open(src).convert("RGB")
        if alias_name:
            im.save(os.path.join(SHOT_DIR, alias_name), "PNG")
        thumb = im.resize((cell_w, cell_h), Image.LANCZOS)
        r, c = divmod(idx, cols)
        x = pad + c * (cell_w + gap)
        y = header_h + r * (cell_h + cap_h + gap)
        draw.rectangle([x - 1, y - 1, x + cell_w, y + cell_h], outline=(104, 128, 154), width=1)
        canvas.paste(thumb, (x, y))
        draw.text((x + 2, y + cell_h + 6), caption, fill=(214, 224, 236), font=f_cap)

    if missing:
        print(f"WARNING: missing shots for {out_name}: {missing}", file=sys.stderr)
        return 1
    out = os.path.join(OUT_DIR, out_name)
    canvas.save(out, "PNG", optimize=True)
    print(f"Wrote {out} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(out):,} B)")
    return 0


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    rc = 0
    rc |= build_grid(
        "RetroRadio v1.2.1 · 全幅电波地图 + 三档滑盖抽屉真机对比",
        SHEET_ITEMS, 3, 1, 320, 480, "sheet_3states_composite.png", save_aliases=True
    )
    rc |= build_grid(
        "RetroRadio v1.2.1 · iPhone 4s (iOS 6.1.3) 真机 10 屏验收总览",
        PORTRAIT_ITEMS, 5, 2, 320, 480, "v121_ui_composite.png", save_aliases=True
    )
    rc |= build_grid(
        "RetroRadio v1.2.1 · 四款横屏拟物机壳真机总览 (960×640)",
        LANDSCAPE_ITEMS, 2, 2, 480, 320, "landscape_skins_composite.png", save_aliases=False
    )
    return rc


if __name__ == "__main__":
    sys.exit(main())
