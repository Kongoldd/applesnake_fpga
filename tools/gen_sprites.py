# -*- coding: utf-8 -*-
"""Build the 30x30 sprite set for Apple Snake and emit rtl/sprite_rom.v.

Sprites are taken from Piskel .c exports (set APPLESNAKE_SPRITES_DIR or place
in assets/sprites/) plus a generated apple and black hole.  Every sprite is
30x30 pixels, placed in a 32x32 VGA cell with a 1 px margin.

Colour codes (3 bit, VGA palette): 0 transparent(sky) 1 black 2 red 3 green
4 yellow 5 blue 6 magenta 7 white.

Variants (index = variant, ROM address = variant*32 + row):
    0 floor   1 stone   2 apple   3 hole
    4..7   head  r0..r3      (r = 90 deg clockwise, r0 faces +x)
    8..11  body  r0..r3
    12..19 bend  b0..b7      (rotations of the corner, then its mirror)
    20..23 tail  r0..r3

Writes:
    rtl/sprite_rom.v      24 x 30 x 90 bit combinational ROM
    docs/sprites_all.png  preview strip of all 24 variants
"""
import math
import os
import re

from PIL import Image

SZ = 30
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC_DIR = os.environ.get("APPLESNAKE_SPRITES_DIR", os.path.join(ROOT, "assets", "sprites"))
DOCS = os.path.join(ROOT, "docs")

PALETTE_RGB = {
    0: (0, 255, 255), 1: (0, 0, 0), 2: (255, 0, 0), 3: (0, 255, 0),
    4: (255, 255, 0), 5: (0, 0, 255), 6: (255, 0, 255), 7: (255, 255, 255),
}


# --------------------------------------------------------------------------
# loading
# --------------------------------------------------------------------------
def _piskel_code(v):
    """Piskel uint32 0xAABBGGRR -> palette code."""
    if (v & 0xFF000000) == 0:
        return 0
    r = v & 0xFF
    g = (v >> 8) & 0xFF
    b = (v >> 16) & 0xFF
    return {
        (0, 0, 0): 1, (255, 0, 0): 2, (0, 255, 0): 3, (255, 255, 0): 4,
        (0, 0, 255): 5, (255, 0, 255): 6, (255, 255, 255): 7,
        (0, 255, 255): 0,
    }.get((r, g, b), 0)


def load_c(name):
    path = os.path.join(SRC_DIR, name + ".c")
    text = open(path, encoding="utf-8", errors="replace").read()
    vals = [int(h, 16) for h in re.findall(r"0x[0-9a-fA-F]{8}", text)]
    assert len(vals) >= SZ * SZ, (name, len(vals))
    return [[_piskel_code(vals[y * SZ + x]) for x in range(SZ)] for y in range(SZ)]


def _fill_enclosed_sky(g):
    """Turn fully enclosed transparent pixels (mouth interior) into black."""
    from collections import deque
    seen = [[False] * SZ for _ in range(SZ)]
    q = deque()
    for x in range(SZ):
        for y in (0, SZ - 1):
            if g[y][x] == 0 and not seen[y][x]:
                seen[y][x] = True
                q.append((x, y))
    for y in range(SZ):
        for x in (0, SZ - 1):
            if g[y][x] == 0 and not seen[y][x]:
                seen[y][x] = True
                q.append((x, y))
    while q:
        x, y = q.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < SZ and 0 <= ny < SZ and not seen[ny][nx] and g[ny][nx] == 0:
                seen[ny][nx] = True
                q.append((nx, ny))
    out = [row[:] for row in g]
    for y in range(SZ):
        for x in range(SZ):
            if out[y][x] == 0 and not seen[y][x]:
                out[y][x] = 1
    return out


# --------------------------------------------------------------------------
# transforms
# --------------------------------------------------------------------------
def rot(g, r):
    """Rotate by r * 90 deg clockwise (screen coordinates, y down)."""
    for _ in range(r % 4):
        g = [[g[SZ - 1 - x][y] for x in range(SZ)] for y in range(SZ)]
    return g


def mirror_x(g):
    return [[g[y][SZ - 1 - x] for x in range(SZ)] for y in range(SZ)]


# --------------------------------------------------------------------------
# generated apple / black hole
# --------------------------------------------------------------------------
def _dilate(m):
    out = [[False] * SZ for _ in range(SZ)]
    for y in range(SZ):
        for x in range(SZ):
            if m[y][x]:
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        nx, ny = x + dx, y + dy
                        if 0 <= nx < SZ and 0 <= ny < SZ:
                            out[ny][nx] = True
    return out


def make_apple():
    g = [[0] * SZ for _ in range(SZ)]
    body = [[False] * SZ for _ in range(SZ)]
    leaf = [[False] * SZ for _ in range(SZ)]
    stem = [[False] * SZ for _ in range(SZ)]

    for y in range(SZ):
        for x in range(SZ):
            dx = x - 14.5
            dy = y - 16.0
            if (dx / 10.8) ** 2 + (dy / 11.8) ** 2 <= 1.0:
                if not (y <= 10 and abs(x - 14.5) <= 2.0):
                    body[y][x] = True
    for y in range(SZ):
        for x in range(SZ):
            dx = x - 21.0
            dy = y - 6.5
            if (dx / 4.2) ** 2 + (dy / 2.3) ** 2 <= 1.0:
                leaf[y][x] = True
    for y in range(4, 10):
        x = 15 + (y - 4) // 3
        stem[y][x] = True
        stem[y][x + 1] = True

    for m in (stem, leaf, body):
        ol = _dilate(m)
        for y in range(SZ):
            for x in range(SZ):
                if ol[y][x] and not m[y][x]:
                    g[y][x] = 1
    for y in range(SZ):
        for x in range(SZ):
            if leaf[y][x]:
                g[y][x] = 3
            if stem[y][x]:
                g[y][x] = 1
            if body[y][x]:
                g[y][x] = 2
    for y in range(SZ):
        for x in range(SZ):
            dx = x - 9.5
            dy = y - 12.0
            if (dx / 2.0) ** 2 + (dy / 2.8) ** 2 <= 1.0 and body[y][x]:
                g[y][x] = 7
    return g


def make_hole():
    g = [[0] * SZ for _ in range(SZ)]
    cx = cy = 14.5
    for y in range(SZ):
        for x in range(SZ):
            d = math.hypot(x - cx, y - cy)
            if d <= 13.6:
                g[y][x] = 1
            if 10.4 <= d <= 11.6:
                g[y][x] = 7
            elif 6.0 <= d <= 7.2:
                ang = math.degrees(math.atan2(y - cy, x - cx)) % 360.0
                if not (40.0 <= ang <= 100.0):
                    g[y][x] = 7
            elif d <= 1.6:
                g[y][x] = 7
    return g


# --------------------------------------------------------------------------
# variant set
# --------------------------------------------------------------------------
def build_variants():
    """List of 24 grids: [floor, stone, apple, hole, head r0-3, body r0-3,
    bend b0-7, tail r0-3]."""
    floor = load_c("地板")
    stone = load_c("石头")
    head = _fill_enclosed_sky(load_c("蛇头"))
    body = load_c("蛇身")
    bend_a = load_c("蛇身弯曲")
    tail = load_c("蛇尾")
    apple = make_apple()
    hole = make_hole()

    v = [floor, stone, apple, hole]
    v += [rot(head, r) for r in range(4)]
    v += [rot(body, r) for r in range(4)]
    v += [rot(bend_a, r) for r in range(4)]
    bend_b = mirror_x(bend_a)
    v += [rot(bend_b, r) for r in range(4)]
    v += [rot(tail, r) for r in range(4)]
    assert len(v) == 24
    return v


# --------------------------------------------------------------------------
# ROM emitter
# --------------------------------------------------------------------------
def emit_mif(variants, path):
    """Emit a MIF for a MegaWizard 1-port ROM (altsyncram): 1024 x 90 bit.
    addr = {variant[4:0], row[4:0]}; pixel x = word[3*x +: 3].  Only the
    24*32 = 768 addresses used by the game carry data, the rest are zero."""
    lines = ["WIDTH=90;", "DEPTH=1024;", "ADDRESS_RADIX=UNS;",
             "DATA_RADIX=HEX;", "CONTENT BEGIN"]
    for addr in range(1024):
        vi, row = addr // 32, addr % 32
        w = 0
        if vi < len(variants) and row < SZ:
            g = variants[vi]
            for x in range(SZ):
                w |= (g[row][x] & 7) << (3 * x)
        lines.append("%d : %s;" % (addr, format(w, "023X")))
    lines.append("END;")
    with open(path, "w", encoding="ascii", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote", path, "(%d words)" % (len(variants) * SZ))


def save_preview(variants, path):
    tile = 120
    cols = 8
    rows = 3
    im = Image.new("RGB", (cols * tile, rows * tile), (0, 120, 120))
    px = im.load()
    for vi, g in enumerate(variants):
        ox = (vi % cols) * tile
        oy = (vi // cols) * tile
        # cyan backdrop inside each tile
        for yy in range(tile):
            for xx in range(tile):
                px[ox + xx, oy + yy] = PALETTE_RGB[0]
        for y in range(SZ):
            for x in range(SZ):
                c = g[y][x]
                if c:
                    x0 = ox + x * 4
                    y0 = oy + y * 4
                    for dy in range(4):
                        for dx in range(4):
                            px[x0 + dx, y0 + dy] = PALETTE_RGB[c]
    im.save(path)
    print("wrote", path)


if __name__ == "__main__":
    V = build_variants()
    emit_mif(V, os.path.join(ROOT, "quartus", "mif", "sprite_rom.mif"))
    save_preview(V, os.path.join(DOCS, "sprites_all.png"))
