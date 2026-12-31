# -*- coding: utf-8 -*-
"""
gen_levels.py -- parse the MATLAB appleSnake levels and generate

  * quartus/mif/level_rom.mif : 4096 x 3 bit (addr = {level[2:0], idx[8:0]})
  * docs/levels_all.png       : 7 built-in levels preview (21x16 cells)
  * docs/levels.json          : level data for the python preview / fake board

New geometry (spec 8/13/16): 21 columns x 16 rows, 30x30 px per cell.
Cell index idx = y*21 + x (row-major from 0).  Cell codes:
    0 air, 1 dirt, 2 exit(hole), 3 apple, 4 stone, 5 snake head.
Snake body/tail are NOT in the terrain: the head faces right and the two
cells left of the head are body/tail.

Built-in levels: MATLAB Map2..Map8 -> level slots 1..7 (Map1 is the tutorial
and is dropped, as before).  A 15x15 MATLAB map is embedded into the 21x16
board at offset OX=3, OY=1; all snake body/tail markers become 0 and the head
becomes code 5.  The start of every embedded level must be a flat, right
facing 3-cell snake (head + body + tail to its left).
"""
import os
import re
import json
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
MATLAB_SRC = os.environ.get("APPLESNAKE_MATLAB_SRC", os.path.join(ROOT, "appleSnake.m"))
MIF = os.path.join(ROOT, "quartus", "mif", "level_rom.mif")
DOCS = os.path.join(ROOT, "docs")

W, H = 21, 16
CELLS = W * H
OX, OY = 3, 1          # 15x15 -> 21x16 embedding offset
DEPTH = 4096           # 8 slots x 512
ADDR_PER_LEVEL = 512


def parse_maps(path=None):
    """Return {1..8: [[int]*15]*15} from appleSnake.m."""
    path = path or MATLAB_SRC
    with open(path, "r", encoding="gbk", errors="replace") as fh:
        src = fh.read()
    out = {}
    for m in re.finditer(r"Map\{(\d+)\}\s*=\s*\[(.*?)\]", src, re.S):
        lv = int(m.group(1))
        rows = []
        for line in m.group(2).strip().splitlines():
            line = line.strip()
            if not line or "]" in line or "[" in line:
                continue
            vals = [int(v) for v in re.findall(r"-?\d+", line)]
            if vals:
                rows.append(vals)
        # keep the first 15 complete rows
        rows = [r for r in rows if len(r) == 15][:15]
        if lv in range(1, 9) and len(rows) == 15:
            out[lv] = rows
    return out


def build_level(rows):
    """Return (grid 21x16, (hx,hy)).  Raises on bad snake start."""
    grid = [[0] * W for _ in range(H)]
    head = None
    for y in range(15):
        for x in range(15):
            v = rows[y][x]
            gx, gy = x + OX, y + OY
            if v == -1:
                head = (gx, gy)
            elif v < 0:
                pass                      # body / tail are implied
            elif 1 <= v <= 4:
                grid[gy][gx] = v
    if head is None:
        raise ValueError("no snake head (-1) in map")
    hx, hy = head
    if hx < 2:
        raise ValueError("head too close to the left border")
    for dx in (1, 2):
        if grid[hy][hx - dx] != 0:
            raise ValueError("cell left of head is not empty at (%d,%d)" % (hx - dx, hy))
    grid[hy][hx] = 5
    return grid, head


def make_mif(slots):
    """slots: {level_slot(1..7): grid} -> list of 4096 values."""
    mem = [0] * DEPTH
    for lv, grid in slots.items():
        assert 1 <= lv <= 7
        base = lv * ADDR_PER_LEVEL
        for y in range(H):
            for x in range(W):
                mem[base + y * W + x] = grid[y][x]
    return mem


def write_mif(mem, path=None):
    path = path or MIF
    os.makedirs(os.path.dirname(path), exist_ok=True)
    lines = ["-- level_rom.mif : 4096 x 3 bit, addr = {level[2:0], idx[8:0]}",
             "-- idx = y*21 + x, cell code 0 air 1 dirt 2 exit 3 apple 4 stone 5 head",
             "WIDTH=3;", "DEPTH=%d;" % len(mem),
             "ADDRESS_RADIX=UNS;", "DATA_RADIX=UNS;"]
    lines.append("CONTENT BEGIN")
    for i, v in enumerate(mem):
        lines.append("%d : %d;" % (i, v))
    lines.append("END;")
    with open(path, "w", encoding="ascii", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")
    print("wrote", path, "(%d words)" % len(mem))


def write_json(slots, path=None):
    path = path or os.path.join(DOCS, "levels.json")
    data = {}
    for lv, grid in slots.items():
        data[str(lv)] = {"grid": grid}
    with open(path, "w", encoding="ascii") as fh:
        json.dump(data, fh)
    print("wrote", path)


def write_preview(slots, path=None):
    from PIL import Image, ImageDraw
    path = path or os.path.join(DOCS, "levels_all.png")
    SCALE = 16
    tw, th = W * SCALE, H * SCALE
    cols = 4
    rows = (len(slots) + cols - 1) // cols
    im = Image.new("RGB", (tw * cols + 8 * (cols + 1), th * rows + 8 * (rows + 1)), (0, 0, 0))
    dr = ImageDraw.Draw(im)
    colors = {0: (0, 255, 255), 1: (255, 255, 0), 2: (0, 0, 0),
              3: (255, 0, 0), 4: (0, 0, 0), 5: (0, 255, 0)}
    for k, lv in enumerate(sorted(slots)):
        grid = slots[lv]
        ox = 8 + (k % cols) * (tw + 8)
        oy = 8 + (k // cols) * (th + 8)
        for y in range(H):
            for x in range(W):
                v = grid[y][x]
                c = colors.get(v, (0, 255, 255))
                dr.rectangle([ox + x * SCALE, oy + y * SCALE,
                              ox + (x + 1) * SCALE - 1, oy + (y + 1) * SCALE - 1], fill=c)
    im.save(path)
    print("wrote", path)


def main():
    maps = parse_maps()
    if len(maps) < 8:
        print("WARNING: only maps", sorted(maps.keys()), "parsed")
    slots = {}
    for lv in range(1, 8):            # Map2..Map8
        grid, head = build_level(maps[lv + 1])
        slots[lv] = grid
        print("level %d (Map%d): head=(%d,%d)" % (lv, lv + 1, head[0], head[1]))
    write_mif(make_mif(slots))
    write_json(slots)
    write_preview(slots)


if __name__ == "__main__":
    main()
