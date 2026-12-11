#!/usr/bin/env python3
"""Generate the Lumone dark + amber app icons (no external libs)."""
import struct
import zlib


def png_bytes(w, h, pixels):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(pixels[y * w * 4:(y + 1) * w * 4])
    comp = zlib.compress(bytes(raw), 9)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) +
            chunk(b"IDAT", comp) + chunk(b"IEND", b""))


def render(size, path):
    bg = (14, 15, 18)
    raised = (23, 25, 30)
    amber = (240, 180, 41)
    amber_dim = (138, 106, 30)
    px = bytearray()
    for y in range(size):
        for x in range(size):
            r, g, b = bg
            # subtle top raised area
            if y > size * 0.62:
                r, g, b = raised
            # amber horizontal light band
            band_top = size * 0.40
            band_bot = size * 0.52
            if band_top <= y < band_bot and size * 0.16 <= x < size * 0.84:
                r, g, b = amber
            # dim amber dot (music note stand-in)
            cx, cy, rad = size * 0.5, size * 0.72, size * 0.12
            if (x - cx) ** 2 + (y - cy) ** 2 <= rad ** 2:
                r, g, b = amber_dim
            px.extend((r, g, b, 255))
    with open(path, "wb") as f:
        f.write(png_bytes(size, size, px))


if __name__ == "__main__":
    import os
    out = os.path.join(os.path.dirname(__file__), "..", "Resources")
    os.makedirs(out, exist_ok=True)
    render(57, os.path.join(out, "Icon.png"))
    render(114, os.path.join(out, "Icon@2x.png"))
    print("icons written")
