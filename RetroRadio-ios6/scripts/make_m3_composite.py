#!/usr/bin/env python3
"""Build M3 acceptance composites & map detail crops from iPhone 4s 640x960 / 960x640 shots.

Outputs:
  - evidence/M3/m3_ui_composite.png          (5x2 portrait overview, v1.2.0 header)
  - evidence/M3/landscape_skins_composite.png (2x2 landscape 4-skin overview)
  - evidence/M3/details/*.png                 (cropped map comparisons)
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
RR_ROOT = os.path.dirname(SCRIPT_DIR)
M3_DIR = os.path.join(RR_ROOT, "evidence", "M3")
M2_SHOT_DIR = os.path.join(RR_ROOT, "evidence", "M2", "screenshots")
SHOT_DIR = os.path.join(M3_DIR, "screenshots")
DETAIL_DIR = os.path.join(M3_DIR, "details")

PORTRAIT_ITEMS = [
    ("retroradio_shot_m2_01_map_china.png", "01_map_china.png", "01 首页地图 · 超采样全景+信标"),
    ("retroradio_shot_m2_02_map_china_gd_expanded.png", "02_map_china_gd_expanded.png", "02 华南矢量放大 · 广东居中展开"),
    ("retroradio_shot_m2_03_map_world.png", "03_map_world.png", "03 世界地图 · Robinson 6 大洲"),
    ("retroradio_shot_m2_04_map_world_europe_play.png", "04_map_world_europe_play.png", "04 欧洲矢量放大 · 真实地理分布"),
    ("retroradio_shot_m2_05_blindbox_cassette.png", "05_blindbox_cassette.png", "05 卡带盲盒 · 高清封面+抽一盘"),
    ("retroradio_shot_m2_06_list_secondary_minibar.png", "06_list_secondary_minibar.png", "06 二级目录页 · 清理401坏链"),
    ("retroradio_shot_m2_07_settings_secondary_minibar.png", "07_settings_secondary_minibar.png", "07 二级设置页 · MiniBar贴底"),
    ("retroradio_shot_m2_08_nowplaying_dial_playing.png", "08_nowplaying_dial_playing.png", "08 竖屏播放页 · 曲名/滚轮正常"),
    ("retroradio_shot_m2_09_nowplaying_cover_flip.png", "09_nowplaying_cover_flip.png", "09 竖屏翻面 · 速率平滑非0.0"),
    ("retroradio_shot_m2_10_nowplaying_dial_loading.png", "10_nowplaying_dial_loading.png", "10 竖屏加载态 · 寻台扫描+菊花"),
]

LANDSCAPE_ITEMS = [
    ("retroradio_shot_land_01_marantz.png", "01 马兰士蓝光 · Marantz 风格"),
    ("retroradio_shot_land_02_walnut.png", "02 胡桃木胆机 · Walnut Tube"),
    ("retroradio_shot_land_03_braun.png", "03 博朗极简 · Braun SK 风格"),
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


def build_portrait_composite():
    cell_w, cell_h = 320, 480
    cols, rows = 5, 2
    gap, cap_h, header_h, pad = 16, 30, 56, 20
    canvas_w = pad * 2 + cols * cell_w + (cols - 1) * gap
    canvas_h = header_h + rows * (cell_h + cap_h) + (rows - 1) * gap + pad

    canvas = Image.new("RGB", (canvas_w, canvas_h), (14, 18, 26))
    draw = ImageDraw.Draw(canvas)
    f_title = load_font(22)
    f_cap = load_font(13)

    draw.text((pad, 16), "RetroRadio v1.2.0 · iPhone 4s (iOS 6.1.3) 真机 10 屏验收总览", fill=(238, 198, 108), font=f_title)

    missing = []
    for idx, (raw_name, alias_name, caption) in enumerate(PORTRAIT_ITEMS):
        src = os.path.join(SHOT_DIR, raw_name)
        if not os.path.isfile(src):
            missing.append(raw_name)
            continue
        im = Image.open(src).convert("RGB")
        im.save(os.path.join(SHOT_DIR, alias_name), "PNG")
        thumb = im.resize((cell_w, cell_h), Image.LANCZOS)
        r, c = divmod(idx, cols)
        x = pad + c * (cell_w + gap)
        y = header_h + r * (cell_h + cap_h + gap)
        draw.rectangle([x - 1, y - 1, x + cell_w, y + cell_h], outline=(104, 128, 154), width=1)
        canvas.paste(thumb, (x, y))
        draw.text((x + 2, y + cell_h + 6), caption, fill=(214, 224, 236), font=f_cap)

    if missing:
        print(f"WARNING: missing portrait shots: {missing}", file=sys.stderr)
        return 1
    out = os.path.join(M3_DIR, "m3_ui_composite.png")
    canvas.save(out, "PNG", optimize=True)
    print(f"Wrote {out} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(out):,} B)")
    return 0


def build_landscape_composite():
    cell_w, cell_h = 480, 320
    cols, rows = 2, 2
    gap, cap_h, header_h, pad = 18, 28, 54, 20
    canvas_w = pad * 2 + cols * cell_w + (cols - 1) * gap
    canvas_h = header_h + rows * (cell_h + cap_h) + (rows - 1) * gap + pad

    canvas = Image.new("RGB", (canvas_w, canvas_h), (14, 18, 26))
    draw = ImageDraw.Draw(canvas)
    f_title = load_font(20)
    f_cap = load_font(13)

    draw.text((pad, 15), "RetroRadio v1.2.0 · 四款横屏拟物机壳真机总览 (960×640)", fill=(238, 198, 108), font=f_title)

    missing = []
    for idx, (fname, caption) in enumerate(LANDSCAPE_ITEMS):
        src = os.path.join(SHOT_DIR, fname)
        if not os.path.isfile(src):
            missing.append(fname)
            continue
        im = Image.open(src).convert("RGB")
        thumb = im.resize((cell_w, cell_h), Image.LANCZOS)
        r, c = divmod(idx, cols)
        x = pad + c * (cell_w + gap)
        y = header_h + r * (cell_h + cap_h + gap)
        draw.rectangle([x - 1, y - 1, x + cell_w, y + cell_h], outline=(104, 128, 154), width=1)
        canvas.paste(thumb, (x, y))
        draw.text((x + 2, y + cell_h + 6), caption, fill=(214, 224, 236), font=f_cap)

    if missing:
        print(f"WARNING: missing landscape shots: {missing}", file=sys.stderr)
        return 1
    out = os.path.join(M3_DIR, "landscape_skins_composite.png")
    canvas.save(out, "PNG", optimize=True)
    print(f"Wrote {out} ({canvas.size[0]}x{canvas.size[1]}, {os.path.getsize(out):,} B)")
    return 0


def build_map_detail_crops():
    os.makedirs(DETAIL_DIR, exist_ok=True)
    f_lbl = load_font(16)
    comparisons = [
        ("compare_02_south_china.png", "02_map_china_gd_expanded.png", (0, 128, 640, 344), "华南放大对比: M2 vs v1.2.0 (1:1 矢量烘焙)"),
        ("compare_04_europe.png", "04_map_world_europe_play.png", (0, 128, 640, 532), "欧洲放大对比: M2 vs v1.2.0 (真实地理分布)"),
        ("compare_01_china_overview.png", "01_map_china.png", (0, 128, 640, 532), "中国全景对比: M2 vs v1.2.0 (3× 超采样)"),
        ("compare_03_world_overview.png", "03_map_world.png", (0, 128, 640, 532), "世界全景对比: M2 vs v1.2.0 (Robinson 3× 超采样)"),
    ]
    for out_name, shot_name, box, title in comparisons:
        m3_p = os.path.join(SHOT_DIR, shot_name)
        m2_p = os.path.join(M2_SHOT_DIR, shot_name)
        if not os.path.isfile(m3_p):
            continue
        im3 = Image.open(m3_p).convert("RGB").crop(box)
        if os.path.isfile(m2_p):
            im2 = Image.open(m2_p).convert("RGB").crop(box)
            cw, ch = im3.size
            comp = Image.new("RGB", (cw * 2 + 24, ch + 62), (14, 18, 26))
            d = ImageDraw.Draw(comp)
            d.text((10, 8), title, fill=(238, 198, 108), font=f_lbl)
            d.text((10, 32), "M2 基线", fill=(180, 196, 214), font=load_font(13))
            d.text((cw + 18, 32), "v1.2.0 M3 精修", fill=(120, 232, 160), font=load_font(13))
            comp.paste(im2, (8, 52))
            comp.paste(im3, (cw + 16, 52))
            out_p = os.path.join(DETAIL_DIR, out_name)
            comp.save(out_p, "PNG", optimize=True)
            print(f"Wrote {out_p} ({comp.size[0]}x{comp.size[1]})")
        else:
            out_p = os.path.join(DETAIL_DIR, out_name)
            im3.save(out_p, "PNG", optimize=True)
            print(f"Wrote {out_p}")


def main():
    os.makedirs(M3_DIR, exist_ok=True)
    rc = 0
    rc |= build_portrait_composite()
    rc |= build_landscape_composite()
    build_map_detail_crops()
    return rc


if __name__ == "__main__":
    sys.exit(main())
