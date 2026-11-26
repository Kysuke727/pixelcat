#!/usr/bin/env python3
"""Placeholder 64x64 icons for the equipment work: five new materials and three pieces of gear.

Pure stdlib. Each icon is drawn on a 32x32 canvas with a dark outline and scaled x2, like the
other item icons, so they sit well beside crafting_wood.png and friends. The artist replaces them:
keep the file names and the 64x64 size and nothing else has to change.

  python3 tools/make_gear_icons.py                  # writes assets/objects/items/*.png
  python3 tools/make_gear_icons.py --sheet out.png  # also writes a contact sheet to look at
"""
import math
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "objects" / "items"
N = 32

OUTLINE = (92, 58, 75, 255)  # the same dark plum the game uses for outlines
WHITE = (255, 255, 255, 255)


def rgb(r, g, b):
    return (r, g, b, 255)


class Canvas:
    def __init__(self):
        self.px = [[None] * N for _ in range(N)]

    def set(self, x, y, color):
        x, y = int(x), int(y)
        if 0 <= x < N and 0 <= y < N:
            self.px[y][x] = color

    def get(self, x, y):
        if 0 <= x < N and 0 <= y < N:
            return self.px[y][x]
        return None

    def ellipse(self, cx, cy, rx, ry, color):
        for y in range(N):
            for x in range(N):
                if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                    self.set(x, y, color)

    def squircle(self, cx, cy, rx, ry, power, color):
        for y in range(N):
            for x in range(N):
                if abs((x + 0.5 - cx) / rx) ** power + abs((y + 0.5 - cy) / ry) ** power <= 1.0:
                    self.set(x, y, color)

    def rect(self, x0, y0, x1, y1, color):  # x1 / y1 exclusive
        for y in range(y0, y1):
            for x in range(x0, x1):
                self.set(x, y, color)

    def line(self, x0, y0, x1, y1, color, only_on=False):
        x0, y0, x1, y1 = (int(round(v)) for v in (x0, y0, x1, y1))
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx + dy
        while True:
            if not only_on or self.get(x0, y0) is not None:
                self.set(x0, y0, color)
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy

    def polygon(self, pts, color):
        ys = [p[1] for p in pts]
        for y in range(max(0, int(min(ys))), min(N, int(max(ys)) + 1)):
            yy = y + 0.5
            xs = []
            for i in range(len(pts)):
                (ax, ay), (bx, by) = pts[i], pts[(i + 1) % len(pts)]
                if (ay <= yy < by) or (by <= yy < ay):
                    xs.append(ax + (yy - ay) * (bx - ax) / (by - ay))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                for x in range(int(math.floor(xs[i] + 0.5)), int(math.floor(xs[i + 1] + 0.5))):
                    self.set(x, y, color)

    def recolor(self, fn):
        for y in range(N):
            for x in range(N):
                color = self.px[y][x]
                if color is not None:
                    self.px[y][x] = fn(x, y, color)

    def erase_ellipse(self, cx, cy, rx, ry):
        for y in range(N):
            for x in range(N):
                if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                    self.px[y][x] = None

    def outline(self, color=OUTLINE):
        add = []
        for y in range(N):
            for x in range(N):
                if self.px[y][x] is None:
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        if self.get(x + dx, y + dy) is not None:
                            add.append((x, y))
                            break
        for x, y in add:
            self.px[y][x] = color

    def rgba64(self):
        """The canvas scaled x2 (nearest) as raw RGBA, 64 x 64."""
        out = bytearray()
        for y in range(N):
            row = bytearray()
            for x in range(N):
                row += bytes(self.px[y][x] or (0, 0, 0, 0)) * 2
            out += row
            out += row
        return bytes(out)


def png_bytes(rgba, w, h):
    raw = b"".join(b"\x00" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))


# ---------------------------------------------------------------------------------------------
# materials

def jelly():
    c = Canvas()
    body, dark, light = rgb(140, 222, 152), rgb(92, 178, 112), rgb(205, 250, 210)
    c.squircle(16, 18, 11, 9, 3.0, body)
    c.recolor(lambda x, y, col: dark if y >= 23 else col)
    c.ellipse(11.5, 13.5, 3.4, 2.0, light)
    c.set(15, 12, WHITE)
    c.set(16, 12, WHITE)
    c.set(21, 15, light)
    c.outline()
    return c


def horn():
    c = Canvas()
    bone, shade, groove, tip = rgb(247, 234, 204), rgb(214, 188, 148), rgb(176, 146, 110), rgb(140, 108, 88)
    p0, p1, p2 = (11.0, 26.0), (7.0, 12.0), (23.0, 4.5)
    pts = []
    for i in range(61):
        t = i / 60.0
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1]
        pts.append((x, y, 4.8 * (1 - t) + 0.8 * t))
    for x, y, r in pts:
        c.ellipse(x, y, r, r, shade)
    for x, y, r in pts:
        c.ellipse(x - 0.9, y - 0.9, max(r - 0.9, 0.4), max(r - 0.9, 0.4), bone)
    for k in (12, 23, 34):  # grooves across the horn
        x, y, r = pts[k]
        x2, y2, _ = pts[k + 2]
        n = math.hypot(x2 - x, y2 - y) or 1.0
        nx, ny = -(y2 - y) / n, (x2 - x) / n
        c.line(x + nx * r, y + ny * r, x - nx * r, y - ny * r, groove, only_on=True)
    for x, y, r in pts[-8:]:
        c.ellipse(x, y, max(r, 0.5), max(r, 0.5), tip)
    c.outline()
    return c


def wing():
    c = Canvas()
    body, dark, light = rgb(156, 116, 206), rgb(106, 72, 158), rgb(202, 172, 240)
    c.polygon([(4, 25), (6, 13), (25, 3), (23, 10), (30, 12), (25, 17), (28, 23), (19, 20), (16, 27), (11, 22)], body)
    for tip in ((25, 3), (30, 12), (28, 23), (16, 27)):
        c.line(5, 24, tip[0], tip[1], dark, only_on=True)
    c.line(7, 13, 24, 4, light, only_on=True)
    c.ellipse(5.5, 23.5, 2.0, 2.0, dark)
    c.outline()
    return c


def cloth():
    c = Canvas()
    pink, cream, stitch = rgb(255, 196, 214), rgb(255, 241, 232), rgb(214, 120, 150)
    x0, y0, x1, y1 = 6, 8, 26, 25
    for y in range(y0, y1):
        for x in range(x0, x1):
            top = y0 + (1 if (x // 3) % 2 == 0 else 0)
            right = x1 - (2 if (y // 3) % 2 == 1 else 0)  # a torn edge
            if y < top or x >= right:
                continue
            c.set(x, y, pink if ((x - x0) // 4 + (y - y0) // 4) % 2 == 0 else cream)
    for x in range(x0 + 2, x1 - 3, 2):
        c.set(x, y1 - 3, stitch)
    for y in range(y0 + 3, y1 - 3, 2):
        c.set(x0 + 1, y, stitch)
    c.outline()
    return c


def draw_bell(c, cx, cy, s):
    gold, dark, light = rgb(255, 214, 77), rgb(206, 148, 38), rgb(255, 245, 168)
    c.ellipse(cx, cy - 8 * s, 2.4 * s, 2.4 * s, dark)                      # loop
    c.ellipse(cx, cy - 1 * s, 7 * s, 7.5 * s, gold)                        # dome
    c.polygon([(cx - 7 * s, cy), (cx + 7 * s, cy), (cx + 10 * s, cy + 7 * s), (cx - 10 * s, cy + 7 * s)], gold)
    c.polygon([(cx + 3 * s, cy - 6 * s), (cx + 7 * s, cy - 1 * s), (cx + 10 * s, cy + 7 * s), (cx + 5 * s, cy + 7 * s)], dark)
    c.polygon([(cx - 5 * s, cy - 5 * s), (cx - 3.5 * s, cy - 5 * s), (cx - 5.5 * s, cy + 5 * s), (cx - 7 * s, cy + 5 * s)], light)
    c.polygon([(cx - 10 * s, cy + 5.5 * s), (cx + 10 * s, cy + 5.5 * s), (cx + 10 * s, cy + 7 * s), (cx - 10 * s, cy + 7 * s)], dark)
    c.ellipse(cx, cy + 8.5 * s, 2.2 * s, 2.0 * s, rgb(110, 72, 52))         # clapper


def bell():
    c = Canvas()
    draw_bell(c, 16, 13, 1.0)
    c.outline()
    return c


# ---------------------------------------------------------------------------------------------
# gear

def claw_sleeves():
    c = Canvas()
    pink, light, dark, cream = rgb(255, 146, 178), rgb(255, 198, 216), rgb(208, 96, 134), rgb(255, 244, 226)
    c.rect(8, 17, 25, 28, pink)
    for x, y in ((8, 17), (24, 17), (8, 27), (24, 27)):
        c.px[y][x] = None
    for y in (20, 23, 26):                       # rows of wound yarn
        for x in range(9, 24):
            c.set(x, y, light if (x + y) % 3 else dark)
    c.rect(9, 14, 24, 18, pink)
    c.ellipse(11, 14, 3.3, 3.6, pink)
    c.ellipse(16, 11.5, 3.5, 3.9, pink)
    c.ellipse(21, 14, 3.3, 3.6, pink)
    for x, y in ((10, 12), (15, 9), (20, 12)):
        c.set(x, y, light)
    for x, ys in ((11, (9, 10)), (16, (5, 6, 7)), (21, (9, 10))):  # claws
        for y in ys:
            c.set(x, y, cream)
    c.line(25, 26, 29, 24, pink)
    c.line(29, 24, 29, 29, pink)
    c.outline()
    return c


def bell_collar():
    c = Canvas()
    band, dark, light = rgb(236, 98, 130), rgb(178, 58, 92), rgb(255, 160, 180)
    c.ellipse(16, 12, 13, 8.5, band)
    c.erase_ellipse(16, 12, 9, 4.6)
    c.recolor(lambda x, y, col: light if y <= 6 else (dark if y >= 17 else col))
    draw_bell(c, 16, 19, 0.62)
    c.outline()
    return c


def bounce_charm():
    c = Canvas()
    green, green_dark, green_light = rgb(140, 222, 152), rgb(92, 178, 112), rgb(205, 250, 210)
    purple, purple_dark, cord = rgb(156, 116, 206), rgb(106, 72, 158), rgb(176, 120, 90)
    c.polygon([(3, 15), (11, 11), (11, 21), (7, 19)], purple)
    c.polygon([(29, 15), (21, 11), (21, 21), (25, 19)], purple)
    c.line(10, 12, 4, 15, purple_dark, only_on=True)
    c.line(22, 12, 28, 15, purple_dark, only_on=True)
    for i in range(21):                          # the cord loop
        a = math.pi * i / 20
        c.set(16 - 5 * math.cos(a), 10 - 6 * math.sin(a), cord)
    c.ellipse(16, 18, 8, 8, green_dark)
    c.ellipse(15.3, 17.2, 7.2, 7.2, green)
    c.ellipse(12.5, 14.5, 2.6, 1.8, green_light)
    c.set(15, 13, WHITE)
    c.outline()
    return c


ICONS = {
    "crafting_jelly": jelly,
    "crafting_horn": horn,
    "crafting_wing": wing,
    "crafting_cloth": cloth,
    "crafting_bell": bell,
    "gear_claw_sleeves": claw_sleeves,
    "gear_bell_collar": bell_collar,
    "gear_bounce_charm": bounce_charm,
}


def write_sheet(path, images):
    """A 4 x 2 contact sheet (x3, on a light background) for a quick look."""
    tile, scale, cols = 64, 3, 4
    rows = (len(images) + cols - 1) // cols
    w, h = cols * tile * scale, rows * tile * scale
    bg = (236, 226, 236)
    buf = bytearray(bytes(bg + (255,)) * (w * h))
    for index, rgba in enumerate(images.values()):
        ox, oy = (index % cols) * tile * scale, (index // cols) * tile * scale
        for y in range(tile):
            for x in range(tile):
                r, g, b, a = rgba[(y * tile + x) * 4:(y * tile + x) * 4 + 4]
                if a == 0:
                    continue
                for dy in range(scale):
                    for dx in range(scale):
                        i = ((oy + y * scale + dy) * w + ox + x * scale + dx) * 4
                        buf[i:i + 4] = bytes((r, g, b, 255))
    Path(path).write_bytes(png_bytes(bytes(buf), w, h))


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    images = {}
    for name, draw in ICONS.items():
        rgba = draw().rgba64()
        images[name] = rgba
        (OUT_DIR / f"{name}.png").write_bytes(png_bytes(rgba, 64, 64))
        print("wrote", (OUT_DIR / f"{name}.png").relative_to(ROOT))
    if "--sheet" in sys.argv:
        write_sheet(sys.argv[sys.argv.index("--sheet") + 1], images)


if __name__ == "__main__":
    main()
