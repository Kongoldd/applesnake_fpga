# -*- coding: utf-8 -*-
"""Render preview PNGs for the 21x16 board (30x30 sprites, tools/gen_sprites.py),
mirroring rtl/vga_ctrl.v: board origin (0,0), cells 30 px, cell index =
gy*21+gx, right 10 px column black, cyan background.

Also used as the renderer of tools/fake_board.py.

Writes:
    docs/vga_preview.png     MENU cover (apple ring + title + snake)
    docs/win_preview.png     WIN frame  ("挑战成功", yellow, static centre)
    docs/death_preview.png   DEATH frame ("菜就多练", red, static centre)
    docs/play_preview.png    PLAY scene, built-in level 7
    docs/editor_preview.png  EDIT workspace after entering the editor
    docs/levels_all.png      all 7 built-in levels
"""
import os
import re

from PIL import Image

import gen_sprites as gs

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DOCS = os.path.join(ROOT, "docs")
TEXROM = os.path.join(ROOT, "quartus", "mif", "text_rom.mif")
LVLROM = os.path.join(ROOT, "quartus", "mif", "level_rom.mif")

PAL = gs.PALETTE_RGB
SZ = gs.SZ            # 30
W, H = 21, 16         # cells
CX0, CY0 = 0, 0

WHITE = (255, 255, 255)
YELLOW = (255, 255, 0)
RED = (255, 0, 0)
SKY = (0, 255, 255)
BLACK = (0, 0, 0)


def parse_mif(path, width=None):
    text = open(path, encoding="ascii", errors="replace").read()
    body = re.search(r"CONTENT BEGIN(.*?)END;", text, re.S).group(1)
    words = {}
    for m in re.finditer(r"(\d+)\s*:\s*([0-9A-Fa-f]+);", body):
        words[int(m.group(1))] = int(m.group(2), 16)
    return words


def load_levels(path=LVLROM):
    """levels[1..7] = (terrain[16][21], head (x,y)); level index 0 is custom."""
    words = parse_mif(path)
    out = {}
    for lv in range(1, 8):
        terr = [[0] * W for _ in range(H)]
        hx = hy = 0
        for gy in range(H):
            for gx in range(W):
                v = words.get(lv * 512 + gy * W + gx, 0)
                if v == 5:
                    hx, hy = gx, gy
                    terr[gy][gx] = 0
                else:
                    terr[gy][gx] = v
        out[lv] = (terr, (hx, hy))
    return out


def dir_of(a, b):
    """direction a -> b: E=0 S=1 W=2 N=3 (mirrors vga_ctrl dir2)."""
    if b[0] == a[0] + 1 and b[1] == a[1]:
        return 0
    if b[1] == a[1] + 1 and b[0] == a[0]:
        return 1
    if b[0] == a[0] - 1 and b[1] == a[1]:
        return 2
    return 3


def snake_variants(cells):
    """mirror of the vga_ctrl variant selection (cells: head first)."""
    n = len(cells)
    out = []
    for k, c in enumerate(cells):
        if k == 0:
            out.append(4 + (dir_of(cells[1], c) if n > 1 else 0))
        elif k == n - 1:
            out.append(20 + dir_of(c, cells[k - 1]))
        else:
            dp = dir_of(c, cells[k - 1])
            dn = dir_of(c, cells[k + 1])
            if dn == (dp + 1) % 4:
                out.append(12 + dp)
            elif dn == (dp + 3) % 4:
                out.append(16 + (dp + 2) % 4)
            else:
                out.append(8 + dp)
    return out


def paint(im, x0, y0, g, clip=True):
    px = im.load()
    for y in range(SZ):
        for x in range(SZ):
            c = g[y][x]
            if c:
                xx, yy = x0 + x, y0 + y
                if clip and (0 <= xx < im.width and 0 <= yy < im.height):
                    px[xx, yy] = PAL[c]


def text_rows(msg):
    words = parse_mif(TEXROM)
    return [words.get(msg * 16 + r, 0) for r in range(16)]


def draw_text(im, msg, cols, x0, y0, scale, color):
    rows = text_rows(msg)
    px = im.load()
    for y in range(16 * scale):
        row = rows[y // scale]
        for x in range(cols * scale):
            c = x // scale
            if c < cols and ((row >> (cols - 1 - c)) & 1):
                xx, yy = x0 + x, y0 + y
                if 0 <= xx < im.width and 0 <= yy < im.height:
                    px[xx, yy] = color


_VCACHE = None


def V():
    global _VCACHE
    if _VCACHE is None:
        _VCACHE = gs.build_variants()
    return _VCACHE


def draw_snake(im, cells, x0=CX0, y0=CY0):
    for (cx, cy), v in zip(cells, snake_variants(cells)):
        paint(im, x0 + cx * SZ, y0 + cy * SZ, V()[v])


def render_menu():
    im = Image.new("RGB", (640, 480), SKY)
    apple = V()[2]
    for x0 in range(0, 640, 40):
        paint(im, x0, 0, apple)
        paint(im, x0, 450, apple)
    for y0 in range(30, 420, 40):
        paint(im, 0, y0, apple)
        paint(im, 610, y0, apple)
    for i, v in enumerate([20] + [8] * 6 + [4]):
        paint(im, 95 + i * SZ, 405, V()[v])
    draw_text(im, 0, 64, 64, 176, 8, WHITE)
    return im


def render_scene(terrain, snake, cursor=None, text=None, spawn=None,
                 edit=False, blink=False):
    """Full 640x480 frame for PLAY / PAUSE / EDIT / WIN / DEATH.

    terrain: 16x21 values; snake: head-first list of (x,y);
    cursor: (x,y) in EDIT; text: None | ('win'|'death') overlaid centred.
    """
    im = Image.new("RGB", (640, 480), BLACK)
    im.paste(SKY, (0, 0, 630, 480))
    px = im.load()
    tmap = {1: 0, 2: 3, 3: 2, 4: 1}
    for gy in range(H):
        for gx in range(W):
            t = terrain[gy][gx]
            if t in tmap:
                paint(im, CX0 + gx * SZ, CY0 + gy * SZ, V()[tmap[t]])
    if snake:
        draw_snake(im, snake)
    if edit and spawn is not None:
        draw_snake(im, [(spawn[0], spawn[1]), (spawn[0] - 1, spawn[1]),
                        (spawn[0] - 2, spawn[1])])
    if cursor is not None:
        x0 = CX0 + cursor[0] * SZ
        y0 = CY0 + cursor[1] * SZ
        if blink:
            for t in range(SZ):
                px[x0 + t, y0] = WHITE
                px[x0 + t, y0 + SZ - 1] = WHITE
                px[x0, y0 + t] = WHITE
                px[x0 + SZ - 1, y0 + t] = WHITE
            for t in range(2, SZ - 2):
                px[x0 + t, y0 + 1] = WHITE
                px[x0 + t, y0 + SZ - 2] = WHITE
                px[x0 + 1, y0 + t] = WHITE
                px[x0 + SZ - 2, y0 + t] = WHITE
        else:
            for t in range(SZ):
                px[x0 + t, y0] = BLACK
                px[x0 + t, y0 + SZ - 1] = BLACK
                px[x0, y0 + t] = BLACK
                px[x0 + SZ - 1, y0 + t] = BLACK
    if text == "win":
        draw_text(im, 1, 80, 160, 208, 4, YELLOW)
    elif text == "death":
        draw_text(im, 2, 96, 128, 208, 4, RED)
    return im


def snake_flat_from_head(head):
    hx, hy = head
    return [(hx, hy), (hx - 1, hy), (hx - 2, hy)]


if __name__ == "__main__":
    levels = load_levels()

    def save(im, name):
        p = os.path.join(DOCS, name)
        im.save(p)
        print("wrote", p)

    save(render_menu(), "vga_preview.png")

    t1, h1 = levels[1]
    sk1 = snake_flat_from_head(h1)
    save(render_scene(t1, sk1, text="win"), "win_preview.png")
    save(render_scene(t1, sk1, text="death"), "death_preview.png")
    save(render_scene([[0] * W for _ in range(H)], None, cursor=(10, 8),
                      edit=True, spawn=(10, 8), blink=True),
         "editor_preview.png")

    t7, h7 = levels[7]
    sk7 = snake_flat_from_head(h7)
    save(render_scene(t7, sk7), "play_preview.png")

    grid = Image.new("RGB", (4 * 640, 2 * 480), BLACK)
    for i in range(7):
        t, h = levels[i + 1]
        grid.paste(render_scene(t, snake_flat_from_head(h)),
                   ((i % 4) * 640, (i // 4) * 480))
    save(grid, "levels_all.png")
