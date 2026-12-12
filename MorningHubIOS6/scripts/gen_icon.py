"""从 AI 原图生成 iOS 6 App 图标全套尺寸（v5：裁到圆角方块本体）。

v4 的 flood fill 成功清掉了灰底和黑边，但保留了原图自带的圆角形状，
外面填蓝后变成「圆角方块 + 蓝底」双框 —— 不对。

iOS 6 图标的正确形态：**满幅直角方形**，SpringBoard 自己加圆角遮罩。
所以这里要裁到圆角方块的外接框（让方块撑满整张图），
此时方块自带的圆角会被系统遮罩覆盖，视觉上就是标准 iOS 图标。

步骤：
  1. flood fill 清灰底/黑边 → 填蓝（v4 已验证有效）；
  2. 找出圆角方块的外接框（= 蓝色填充区域的内边界）；
  3. 裁到该外接框，缩放到目标尺寸；
  4. 因为方块自带圆角，裁切后四角仍是蓝（与方块主色一致），系统再加圆角时完全看不出来。
"""
import os
from collections import deque
from PIL import Image

SRC = r"D:\Document\.dsh\attachments\v1\objects\fd\fd5d5618cb1d195d65702656f3aebd83493ea38c6bd47487648c1b34442b9914"
OUT_DIR = r"D:\workspace\agent\ios6\MorningHubIOS6\Resources"
# 1024 的中间产物只用于人工复查，不进 bundle（会被 Theos 一起打包）。
MASTER_DIR = r"D:\workspace\agent\ios6\MorningHubIOS6\.theos"

im = Image.open(SRC).convert("RGB")
W, H = im.size
px = im.load()


def is_junk(p):
    r, g, b = p
    mx, mn = max(p), min(p)
    avg = (r + g + b) / 3.0
    neutral = (mx - mn) < 30
    return (neutral and 85 < avg < 205) or (mx < 75 and neutral)


visited = bytearray(W * H)
q = deque()
for sx, sy in ((0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)):
    q.append((sx, sy))
    visited[sy * W + sx] = 1

while q:
    x, y = q.popleft()
    if not is_junk(px[x, y]):
        continue
    for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
        if 0 <= nx < W and 0 <= ny < H and not visited[ny * W + nx]:
            visited[ny * W + nx] = 1
            q.append((nx, ny))

# 底色：从方块内部采样偏蓝像素
samples = []
for y in range(0, H, 3):
    for x in range(0, W, 3):
        if visited[y * W + x]:
            continue
        p = px[x, y]
        if p[2] > p[0] + 25 and p[2] > 90:
            samples.append(p)
fill = tuple(sum(s[i] for s in samples) // len(samples) for i in range(3)) if samples else (33, 74, 140)
print(f"底色: {fill}")

# 填充
out = im.copy()
op = out.load()
for y in range(H):
    row = y * W
    for x in range(W):
        if visited[row + x]:
            op[x, y] = fill

# ---- 找圆角方块外接框 ----
# 方块 = 非填充区域。逐行找第一个/最后一个「非纯填充色」像素。
def is_fill(p):
    return all(abs(p[i] - fill[i]) < 14 for i in range(3))


row_bounds = []
for y in range(H):
    first = last = -1
    for x in range(W):
        if not is_fill(op[x, y]):
            if first < 0:
                first = x
            last = x
    if first >= 0:
        row_bounds.append((y, first, last))

col_bounds = []
for x in range(W):
    first = last = -1
    for y in range(H):
        if not is_fill(op[x, y]):
            if first < 0:
                first = y
            last = y
    if first >= 0:
        col_bounds.append((x, first, last))

ys = [b[0] for b in row_bounds]
x0 = min(b[1] for b in row_bounds)
x1 = max(b[2] for b in row_bounds)
y0 = min(ys)
y1 = max(ys)
print(f"圆角方块外接框: x=[{x0},{x1}] y=[{y0},{y1}]  {x1-x0+1}x{y1-y0+1}")

# 取正方形（短边），居中
side = min(x1 - x0 + 1, y1 - y0 + 1)
cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
left = max(0, min(cx - side // 2, W - side))
top = max(0, min(cy - side // 2, H - side))
print(f"正方形裁切: left={left} top={top} side={side}")

crop = out.crop((left, top, left + side, top + side))

# 内缩 1px 去掉裁切接缝
crop = crop.crop((1, 1, side - 1, side - 1))

os.makedirs(OUT_DIR, exist_ok=True)
os.makedirs(MASTER_DIR, exist_ok=True)
master = crop.resize((1024, 1024), Image.LANCZOS)
master.save(os.path.join(MASTER_DIR, "Icon-master.png"), "PNG")
print("已写 Icon-master.png")

SIZES = {
    "Icon.png": 57,
    "Icon@2x.png": 114,
    "Icon-Small.png": 29,
    "Icon-Small@2x.png": 58,
}
for name, sz in SIZES.items():
    o = crop.resize((sz, sz), Image.LANCZOS).convert("RGB")
    path = os.path.join(OUT_DIR, name)
    o.save(path, "PNG", optimize=True)
    print(f"  {name:20s} {sz}x{sz}  {os.path.getsize(path)} B")
print("完成。")
