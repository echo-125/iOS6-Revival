#!/usr/bin/env python3
"""Compose RetroRadio regression evidence overviews (requires Pillow, host-side only)."""
import os, sys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
EVID = os.path.join(ROOT, 'evidence', 'Landscape')
SHOTS = os.path.join(EVID, 'screenshots')

def load_font(size, bold=False):
    candidates = [
        r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" if bold else "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    for c in candidates:
        if os.path.isfile(c):
            try:
                return ImageFont.truetype(c, size)
            except Exception:
                pass
    return ImageFont.load_default()

def build_portrait():
    items = [
        ("retroradio_shot_01_discover.png", "01  发现 · 精选电台"),
        ("retroradio_shot_08_chinese.png", "08  华语 · 分类目录"),
        ("retroradio_shot_02_favorites.png", "02  收藏 · 我的电台"),
        ("retroradio_shot_03_search.png", "03  搜索 · 命中结果"),
        ("retroradio_shot_05_discover_mini.png", "05  播放中 · 迷你播放条"),
        ("retroradio_shot_06_nowplaying.png", "06a 收音机正面 · 右下全屏入口"),
        ("retroradio_shot_06b_nowplaying_cover.png", "06b 3D翻面 · 专辑封面卡"),
        ("retroradio_shot_06c_loading.png", "06c 切台加载态 · 寻台扫描"),
        ("retroradio_shot_04_settings.png", "04  设置 · 数据源与诊断"),
        ("retroradio_shot_07_nodes.png", "07  节点测速 · 延迟与切换"),
    ]
    font = load_font(17)
    title_font = load_font(22, True)
    cell_w, cell_h = 320, 480
    pad, label_h, top_h = 16, 34, 58
    cols, rows = 5, 2
    W = cols * (cell_w + pad) + pad
    H = top_h + rows * (cell_h + label_h + pad) + pad
    canvas = Image.new("RGB", (W, H), (24, 27, 32))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 14), "RetroRadio v1.1.1 · iPhone 4s / iOS 6.1.3 · 10 屏封版总览（06a 右下角为横屏全屏入口）", fill=(240, 224, 190), font=title_font)
    for i, (fn, label) in enumerate(items):
        r, c = divmod(i, cols)
        x = pad + c * (cell_w + pad)
        y = top_h + r * (cell_h + label_h + pad)
        im = Image.open(os.path.join(SHOTS, fn)).convert("RGB").resize((cell_w, cell_h), Image.LANCZOS)
        canvas.paste(im, (x, y))
        draw.rectangle([x, y + cell_h, x + cell_w, y + cell_h + label_h], fill=(38, 42, 49))
        draw.text((x + 8, y + cell_h + 7), label, fill=(232, 232, 232), font=font)
    out = os.path.join(EVID, "screenshots_composite.png")
    canvas.save(out, optimize=True)
    print("saved:", out, canvas.size, os.path.getsize(out))

def build_landscape():
    items = [
        ("retroradio_shot_land_01_marantz.png", "01  蓝光 · Marantz Hi-Fi 蓝光功放接收机"),
        ("retroradio_shot_land_02_walnut.png", "02  胆机 · 胡桃木双模视窗 + 360° 黄铜调谐盘"),
        ("retroradio_shot_land_03_braun.png", "03  博朗 · Dieter Rams 象牙白极简工业风"),
        ("retroradio_shot_land_04_shortwave.png", "04  短波 · 黑金专业通信接收机 + M1–M6 直达键"),
    ]
    font = load_font(20)
    title_font = load_font(26, True)
    cell_w, cell_h = 960, 640
    pad, label_h, top_h = 20, 42, 72
    cols, rows = 2, 2
    W = cols * (cell_w + pad) + pad
    H = top_h + rows * (cell_h + label_h + pad) + pad
    canvas = Image.new("RGB", (W, H), (18, 20, 24))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 18), "RetroRadio v1.1.1 · 横屏全屏拟物收音机 · 4 款经典机壳（480×320 pt @2x）", fill=(240, 224, 190), font=title_font)
    for i, (fn, label) in enumerate(items):
        r, c = divmod(i, cols)
        x = pad + c * (cell_w + pad)
        y = top_h + r * (cell_h + label_h + pad)
        im = Image.open(os.path.join(SHOTS, fn)).convert("RGB")
        if im.size != (cell_w, cell_h):
            im = im.resize((cell_w, cell_h), Image.LANCZOS)
        canvas.paste(im, (x, y))
        draw.rectangle([x, y + cell_h, x + cell_w, y + cell_h + label_h], fill=(34, 38, 44))
        draw.text((x + 10, y + cell_h + 8), label, fill=(232, 232, 232), font=font)
    out = os.path.join(EVID, "landscape_skins_composite.png")
    canvas.save(out, optimize=True)
    print("saved:", out, canvas.size, os.path.getsize(out))

def build_details():
    """Pixel-inspection crops from the new 960x640 device screenshots."""
    outdir = os.path.join(EVID, "details")
    os.makedirs(outdir, exist_ok=True)
    specs = [
        ("01_tuner_4x.png", "retroradio_shot_land_01_marantz.png", (72, 88, 900, 285), 4),
        ("01_controls_4x.png", "retroradio_shot_land_01_marantz.png", (64, 330, 930, 605), 4),
        ("02_dial_3x.png", "retroradio_shot_land_02_walnut.png", (560, 90, 900, 380), 3),
        ("02_cover_volume_3x.png", "retroradio_shot_land_02_walnut.png", (80, 90, 920, 590), 3),
        ("03_tuner_and_controls_3x.png", "retroradio_shot_land_03_braun.png", (480, 80, 920, 500), 3),
        ("04_mkeys_rate_3x.png", "retroradio_shot_land_04_shortwave.png", (30, 270, 510, 525), 3),
        ("04_jog_4x.png", "retroradio_shot_land_04_shortwave.png", (720, 350, 930, 605), 4),
        ("topbar_4x.png", "retroradio_shot_land_01_marantz.png", (0, 0, 960, 64), 4),
    ]
    for name, fn, box, scale in specs:
        im = Image.open(os.path.join(SHOTS, fn)).convert("RGB").crop(box)
        im = im.resize((im.width * scale, im.height * scale), Image.LANCZOS)
        out = os.path.join(outdir, name)
        im.save(out, optimize=True)
        print("saved detail:", out, im.size, os.path.getsize(out))

if __name__ == "__main__":
    build_portrait()
    build_landscape()
    build_details()
