# -*- coding: utf-8 -*-
"""Parse the Piskel .c sprite exports (30x30, 0xAABBGGRR) and inspect them.

Usage:  python tools/piskel_sprites.py        (prints ASCII art of each sprite)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.environ.get("APPLESNAKE_SPRITES_DIR", os.path.join(ROOT, "assets", "sprites"))
FILES = ["地板.c", "石头.c", "蛇头.c", "蛇身.c", "蛇身弯曲.c", "蛇尾.c"]

# 3-bit palette codes used by the FPGA sprite ROM:
#   0 transparent / background, 1 black, 2 red, 3 green,
#   4 yellow, 5 blue, 6 magenta, 7 white
CH = {0: ".", 1: "#", 2: "R", 3: "G", 4: "Y", 5: "B", 6: "M", 7: "W"}


def parse_c(path):
    txt = open(path, encoding="utf-8", errors="replace").read()
    vals = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]{8}", txt)]
    assert len(vals) == 900, (path, len(vals))
    return vals


def px_code(v):
    a = (v >> 24) & 0xFF
    r = v & 0xFF
    g = (v >> 8) & 0xFF
    b = (v >> 16) & 0xFF
    if a == 0:
        return 0
    c = (r, g, b)
    if c == (0, 0, 0):
        return 1
    if c == (255, 0, 0):
        return 2
    if c == (0, 255, 0):
        return 3
    if c == (255, 255, 0):
        return 4
    if c == (0, 0, 255):
        return 5
    if c == (255, 0, 255):
        return 6
    if c == (255, 255, 255):
        return 7
    if c == (0, 255, 255):       # cyan == background -> transparent
        return 0
    raise ValueError("unknown colour %r (0x%08x)" % (c, v))


def load_sprite(name):
    vals = parse_c(os.path.join(SRC, name))
    grid = [[px_code(vals[y * 30 + x]) for x in range(30)] for y in range(30)]
    return grid


def show(name, grid):
    print("=" * 34, name)
    for y in range(30):
        print("%2d " % y + "".join(CH[c] for c in grid[y]))


if __name__ == "__main__":
    for f in FILES:
        show(f, load_sprite(f))
