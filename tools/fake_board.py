# -*- coding: utf-8 -*-
"""tools/fake_board.py -- computer-side rule verification + fake-hardware
board simulation for the 21x16 apple-snake design.

Model mirror of the RTL:
  * Core  = rtl/apple_core.v  (move / push stone / stone fall / gravity /
                                apple growth / exit win / fall-out death)
  * Board = rtl/game_fsm.v + level_loader.v + editor_ctrl.v +
            seg7_ctrl.v + led_ctrl.v  (menu/play/pause/edit/win/death,
            editor tools 0..5, F2 tool, F3 double-press clear,
            F4 validate+save, F5 exit, SW1-3 level select with SW1 MSB)
  * frame() = rtl/vga_ctrl.v via tools/preview_vga.py  (640x480 PNG)

Run:  python tools/fake_board.py
Pass --shots to also render docs/sim_*.png and docs/fake_board_report.txt; exit 1 on FAIL.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import preview_vga as pv

W, H = 21, 16
DIRS = {"U": 0, "D": 1, "L": 2, "R": 3}
DXDY = {0: (0, -1), 1: (0, 1), 2: (-1, 0), 3: (1, 0)}

RESULTS = []


def check(name, cond, detail=""):
    RESULTS.append((name, bool(cond), detail))
    print(("PASS " if cond else "FAIL ") + name +
          (("  -- " + str(detail)) if detail and not cond else ""))


def blank():
    return [[0] * W for _ in range(H)]


def copy2d(t):
    return [row[:] for row in t]


class Core:
    """apple_core.v rules (head first list, 9-bit {y,x} encoding)."""

    def __init__(self, terrain, head, snake=None):
        self.terr = copy2d(terrain)
        hx, hy = head
        if self.terr[hy][hx] == 5:
            self.terr[hy][hx] = 0
        self.snk = snake if snake is not None else \
            [(hx, hy), (hx - 1, hy), (hx - 2, hy)]
        self.apples = 0
        self.event = None

    def _snake_hit(self, x, y):
        return (x, y) in self.snk

    def _body_hit(self, x, y):
        return (x, y) in self.snk[:-1]

    def _stone_fall(self, bx, by):
        r = by + 1
        while True:
            if r > 15:
                return
            if self.terr[r][bx] != 0 or (bx, r) in self.snk:
                self.terr[r - 1][bx] = 4
                return
            r += 1

    def gravity(self):
        while True:
            sup = False
            for (x, y) in self.snk:
                if y != 15 and self.terr[y + 1][x] != 0:
                    sup = True
            if sup:
                return
            if any(y == 15 for _, y in self.snk):
                self.event = "death"
                return
            self.snk = [(x, y + 1) for x, y in self.snk]

    def move(self, d):
        dx, dy = DXDY[d]
        hx, hy = self.snk[0]
        tx, ty = hx + dx, hy + dy
        if not (0 <= tx < W and 0 <= ty < H):
            return
        c = self.terr[ty][tx]
        pushed = False
        bx = by = 0
        if c in (1, 5) or self._snake_hit(tx, ty):
            pass
        else:
            if c == 4:
                bx, by = tx + dx, ty + dy
                if not (0 <= bx < W and 0 <= by < H) or \
                        self.terr[by][bx] != 0 or self._snake_hit(bx, by):
                    self.gravity()
                    return
                pushed = True
            grow = (c == 3)
            win = (c == 2)
            n = len(self.snk)
            new = ([(tx, ty)] + self.snk)[:16]
            self.snk = new[:min(n + 1, 16)] if grow else new[:n]
            if grow:
                self.apples += 1
            self.terr[ty][tx] = 0
            if win:
                self.event = "win"
                return
            if pushed:
                self._stone_fall(bx, by)
        self.gravity()


class Board:
    """game_fsm + editor_ctrl + seg7_ctrl + led_ctrl mirror."""

    def __init__(self, levels):
        self.levels = levels
        self.reset()

    def reset(self):
        self.state = "MENU"
        self.sw = 0
        self.custom_saved = 0
        self.custom = None          # saved workspace (with 5 = head)
        self.terrain = blank()
        self.core = None
        self.level = 0
        self.src = 0                # 0 builtin, 1 custom
        self.apples = 0
        self.time = 0
        self.win_start = None
        self.edit_mode = False
        self.workspace = None
        self.cursor = (10, 8)
        self.tool = 0
        self.spawn = (10, 8)
        self.spawn_valid = False
        self.clr_armed = False
        self.clr_t = 0
        self.edit_bad_until = 0     # failed F4: DP1 shows 'E' for 1 s

    def set_sw(self, v):
        self.sw = v & 7

    def tick(self, ms):
        self.time += ms
        if self.state == "EDIT" and self.clr_armed and \
                self.time - self.clr_t > 2000:
            self.clr_armed = False
        if self.state == "WIN" and self.win_start is not None and \
                self.time - self.win_start >= 1500:
            if self.src == 0 and self.level < 7:
                self._load(False, self.level + 1)
            else:
                self.state = "MENU"

    def _split_custom(self):
        terr = copy2d(self.custom)
        sx = sy = None
        for y in range(H):
            for x in range(W):
                if terr[y][x] == 5:
                    sx, sy = x, y
                    terr[y][x] = 0
        return terr, (sx, sy)

    def _load(self, src, level):
        if src:
            terr, head = self._split_custom()
        else:
            terr, head = self.levels[level]
            terr = copy2d(terr)
        self.terrain = terr
        self.core = Core(terr, head)
        self.src = 1 if src else 0
        self.level = level
        self.apples = 0
        self.win_start = None
        self.state = "PLAY"

    def _enter_edit(self):
        self.edit_mode = True
        self.state = "EDIT"
        self.tool = 0
        self.clr_armed = False
        self.workspace = blank()
        self.spawn = (10, 8)
        self.spawn_valid = False
        self.cursor = (10, 8)

    def _validate(self):
        # F4 validation: only dirt(1), head(5) and exit(2) need to exist
        # (apples are optional; the snake needs 2 free cells on its left).
        if not self.spawn_valid:
            return False
        sx, sy = self.spawn
        ws = self.workspace
        if sx < 2 or ws[sy][sx] != 5:
            return False
        dirt = sum(row.count(1) for row in ws)
        exits = sum(row.count(2) for row in ws)
        heads = sum(row.count(5) for row in ws)
        if dirt == 0 or exits == 0 or heads != 1:
            return False
        if ws[sy][sx - 1] != 0 or ws[sy][sx - 2] != 0:
            return False
        return True

    def _apply_tool(self):
        cx, cy = self.cursor
        ws = self.workspace
        if self.tool == 5:
            if cx < 2:
                return
            if self.spawn_valid and self.spawn != (cx, cy):
                ws[self.spawn[1]][self.spawn[0]] = 0
            ws[cy][cx] = 5
            self.spawn = (cx, cy)
            self.spawn_valid = True
        else:
            ws[cy][cx] = self.tool
            if self.spawn_valid and (cx, cy) == self.spawn:
                self.spawn_valid = False

    def _edit_key(self, k):
        cx, cy = self.cursor
        if k == "U" and cy > 0:
            cy -= 1
        elif k == "D" and cy < 15:
            cy += 1
        elif k == "L" and cx > 0:
            cx -= 1
        elif k == "R" and cx < 20:
            cx += 1
        self.cursor = (cx, cy)
        if k == "F2":
            self.tool = 0 if self.tool == 5 else self.tool + 1
        elif k == "F1":
            self._apply_tool()
        elif k == "F3":
            if self.clr_armed:
                self.clr_armed = False
                self.workspace = blank()
                self.spawn_valid = False
            else:
                self.clr_armed = True
                self.clr_t = self.time
        elif k == "F4":
            if self._validate():
                # F4 = save and try play: start the custom level right away
                self.custom = copy2d(self.workspace)
                self.custom_saved = 1
                self.edit_mode = False
                self.edit_bad_until = 0
                self._load(True, 0)
            else:
                self.edit_bad_until = self.time + 1000
        elif k == "F5":
            self.edit_mode = False
            self.state = "MENU"

    def press(self, k):
        if k == "RST":
            self.reset()
            return
        st = self.state
        if st == "MENU":
            if k == "F4":
                self._enter_edit()
            elif k == "F1" and (self.sw != 0 or self.custom_saved):
                self._load(self.sw == 0, self.sw)
        elif st == "PLAY":
            if k == "F2":
                self.state = "PAUSE"
            elif k == "F5":
                self.state = "MENU"
            elif k == "F6":
                self._load(self.src == 1, self.level)
            elif k in DIRS:
                self.core.move(DIRS[k])
                self.apples = self.core.apples
                if self.core.event == "win":
                    self.state = "WIN"
                    self.win_start = self.time
                elif self.core.event == "death":
                    self.state = "DEATH"
        elif st == "PAUSE":
            if k == "F2":
                self.state = "PLAY"
            elif k == "F5":
                self.state = "MENU"
        elif st == "DEATH":
            if k in ("F1", "F6"):
                self._load(self.src == 1, self.level)
            elif k == "F5":
                self.state = "MENU"
        elif st == "EDIT":
            self._edit_key(k)

    # ---------------- displays -----------------------------------------
    def seg_chars(self):
        st = self.state
        if st == "EDIT":
            c1 = "E" if self.time < self.edit_bad_until else "C"
            return [c1, str(self.tool), None, None]
        if st == "MENU":
            if self.sw == 0:
                c1 = "0" if self.custom_saved else "E"
            else:
                c1 = str(self.sw)
            return [c1, None, None, None]
        c1 = str(self.level) if self.src == 0 else "0"
        sc = min(self.apples, 99)
        return [c1, None, str(sc // 10), str(sc % 10)]

    def led_lit(self):
        st = self.state
        t = self.time
        if st in ("MENU", "PAUSE"):
            return 0xFFFF
        if st == "PLAY":
            return 1 << ((t * 32 // 1000) % 16)   # 32 Hz marquee (31.25 ms)
        if st == "EDIT":
            p = (t // 250) % 30
            return 1 << (p if p <= 15 else 30 - p)
        if st in ("WIN", "DEATH"):
            return 0xFFFF if (t // 125) % 2 == 0 else 0
        return 0xFFFF

    def frame(self):
        if self.state == "MENU":
            return pv.render_menu()
        if self.state == "EDIT":
            return pv.render_scene(
                self.workspace, None, cursor=self.cursor, edit=True,
                spawn=self.spawn if self.spawn_valid else None, blink=True)
        text = {"WIN": "win", "DEATH": "death"}.get(self.state)
        return pv.render_scene(self.core.terr, self.core.snk, text=text)


# =====================================================================
def core_tests():
    def base():
        t = blank()
        for x in range(0, 7):
            t[4][x] = 1
        t[3][4] = 1
        return t

    c = Core(base(), (3, 3))
    c.move(3)
    check("core: dirt blocks the head", c.snk[0] == (3, 3))

    t = blank()
    for x in range(0, 7):
        t[4][x] = 1
    t[3][4] = 3
    c = Core(t, (3, 3))
    c.move(3)
    check("core: apple eaten, grows one cell",
          c.snk[0] == (4, 3) and len(c.snk) == 4 and c.apples == 1 and
          c.terr[3][4] == 0)

    t = blank()
    for x in range(0, 5):
        t[4][x] = 1
    t[3][4] = 4
    t[6][5] = 1
    c = Core(t, (3, 3))
    c.move(3)
    check("core: stone pushed one cell then falls to rest",
          c.snk[0] == (4, 3) and c.terr[5][5] == 4 and c.terr[3][4] == 0)

    t = blank()
    for x in range(0, 6):
        t[4][x] = 1
    t[3][4] = 4
    t[3][5] = 1
    c = Core(t, (3, 3))
    c.move(3)
    check("core: stone push blocked by dirt beyond", c.snk[0] == (3, 3))

    t = blank()
    for x in range(15, 21):
        t[4][x] = 1
    t[3][20] = 4
    c = Core(t, (19, 3))
    c.move(3)
    check("core: stone at right edge cannot be pushed out",
          c.snk[0] == (19, 3))

    t = blank()
    for x in range(0, 5):
        t[4][x] = 1
    t[3][4] = 4
    c = Core(t, (3, 3))
    c.move(3)
    check("core: stone falls out of the bottom and vanishes",
          c.snk[0] == (4, 3) and
          sum(row.count(4) for row in c.terr) == 0)

    t = blank()
    t[6][1] = 1
    t[3][4] = 1
    c = Core(t, (3, 3))
    c.move(3)
    check("core: unsupported snake drops to the support below",
          c.snk == [(3, 5), (2, 5), (1, 5)])

    t = blank()
    t[3][4] = 1
    c = Core(t, (3, 3))
    c.move(3)
    check("core: unsupported snake falls out -> death",
          c.event == "death" and all(y == 15 for _, y in c.snk))

    t = blank()
    for x in range(0, 5):
        t[4][x] = 1
    t[3][4] = 2
    c = Core(t, (3, 3))
    c.move(3)
    check("core: reaching the exit wins",
          c.event == "win" and c.snk[0] == (4, 3) and c.terr[3][4] == 0)

    t = blank()
    t[4][2] = 1
    t[4][3] = 1
    curl = [(2, 2), (2, 3), (3, 3), (3, 2)]
    c = Core(t, (2, 2), snake=curl[:])
    c.move(3)
    check("core: moving into the tail cell is blocked",
          c.snk[0] == (2, 2))

    c = Core(t, (2, 2), snake=curl[:])
    c.move(1)
    check("core: body cell blocks", c.snk[0] == (2, 2))

    t = blank()
    t[4][0] = 1
    c = Core(t, (0, 3), snake=[(0, 3), (0, 2), (0, 1)])
    c.move(2)
    check("core: out-of-board move does nothing", c.snk[0] == (0, 3))

    t = blank()
    t[7][2] = 1
    t[3][2] = 4
    c = Core(t, (2, 4), snake=[(2, 4), (2, 5), (2, 6)])
    c.move(0)
    check("core: pushed stone rests on the snake and snake drops",
          c.snk == [(2, 4), (2, 5), (2, 6)] and c.terr[2][2] == 4)


def board_tests(levels):
    b = Board(levels)
    check("menu: sw=0, no custom -> DP1 'E'",
          b.seg_chars() == ["E", None, None, None])
    b.set_sw(4)
    check("menu: sw=4 (SW1=1) -> DP1 '4'", b.seg_chars()[0] == "4")
    b.set_sw(1)
    check("menu: sw=1 -> DP1 '1'", b.seg_chars()[0] == "1")
    b.set_sw(0)
    b.press("F1")
    check("menu: F1 with sw=0 and no custom does nothing",
          b.state == "MENU")
    b.set_sw(1)
    b.press("F1")
    check("menu: F1 loads built-in level 1",
          b.state == "PLAY" and b.src == 0 and b.level == 1)
    t1, h1 = levels[1]
    check("load: terrain and head match level_rom level 1",
          b.core.terr == t1 and b.core.snk[0] == h1)
    check("play: DP1=1 DP2=blank DP3/4='00'",
          b.seg_chars() == ["1", None, "0", "0"])
    check("play: LED 32 Hz marquee single dot",
          b.led_lit() == 1 and bin(b.led_lit()).count("1") == 1)
    b.tick(32)
    check("play: marquee moves one LED per 31.25 ms",
          b.led_lit() == 2)
    b.press("F2")
    check("pause: F2 pauses", b.state == "PAUSE")
    b.press("F2")
    check("resume: F2 resumes", b.state == "PLAY")
    b.press("F5")
    check("play: F5 returns to menu", b.state == "MENU")

    # ---- editor: default workspace ------------------------------------
    b.set_sw(0)
    b.press("F4")
    check("edit: F4 enters the editor, DP1 'C', DP2 '0'",
          b.state == "EDIT" and b.edit_mode and
          b.seg_chars() == ["C", "0", None, None])
    check("edit: entering editor starts completely empty (no head)",
          not b.spawn_valid and b.spawn == (10, 8) and
          all(v == 0 for row in b.workspace for v in row) and
          b.cursor == (10, 8))
    check("edit: LED 4 Hz single dot", bin(b.led_lit()).count("1") == 1)
    seq = []
    for _ in range(7):
        b.press("F2")
        seq.append(b.tool)
    check("edit: F2 cycles tools 0..5", seq == [1, 2, 3, 4, 5, 0, 1])

    def set_tool(tool):
        for _ in range(6):
            if b.tool == tool:
                return
            b.press("F2")

    def go(x, y):
        while b.cursor[0] < x:
            b.press("R")
        while b.cursor[0] > x:
            b.press("L")
        while b.cursor[1] < y:
            b.press("D")
        while b.cursor[1] > y:
            b.press("U")

    def place(x, y, tool):
        go(x, y)
        set_tool(tool)
        b.press("F1")

    b.press("F4")
    check("edit: F4 with empty board fails, stays editing",
          b.state == "EDIT" and b.custom_saved == 0)
    check("edit: failed F4 shows 'E' on DP1", b.seg_chars()[0] == "E")
    b.tick(1100)
    check("edit: DP1 returns to 'C' after the 1 s fail window",
          b.seg_chars()[0] == "C")

    # build: head (5,2), body (4,2),(3,2); dirt support row 3 x1..6;
    # apple (6,2); exit (9,2)
    for x in range(1, 7):
        place(x, 3, 1)
    place(6, 2, 3)
    place(9, 2, 2)
    place(5, 2, 5)
    check("edit: head placed at (5,2), no default head before",
          b.spawn == (5, 2) and b.workspace[2][5] == 5 and
          b.workspace[8][10] == 0)
    b.press("F4")
    check("edit: valid F4 saves custom and starts playing it",
          b.state == "PLAY" and b.custom_saved == 1 and b.src == 1 and
          b.core.snk[0] == (5, 2))
    check("custom: F4 play shows DP1 '0' + apples 0",
          b.seg_chars() == ["0", None, "0", "0"])
    b.press("F5")
    check("menu: sw=0 with saved custom -> DP1 '0'",
          b.state == "MENU" and b.seg_chars() == ["0", None, None, None])

    b.press("F1")
    check("custom: F1 from menu loads and plays the custom level",
          b.state == "PLAY" and b.src == 1 and b.core.snk[0] == (5, 2))

    b.press("R"); b.press("R")
    check("custom: ate apple(s), DP3/4 shows count",
          b.apples == 1 and b.seg_chars() == ["0", None, "0", "1"])
    b.press("R"); b.press("R")
    check("custom: stepping on the exit wins",
          b.state == "WIN" and b.seg_chars() == ["0", None, "0", "1"])
    on = b.led_lit()
    check("win: all LEDs together (one blink phase)",
          on in (0, 0xFFFF))
    b.tick(125)
    check("win: all LEDs together toggle at 4 Hz",
          b.led_lit() == (0 if on == 0xFFFF else 0xFFFF))
    b.tick(1400)
    check("win: custom level returns to menu after hold",
          b.state == "MENU")
    b.press("RST")
    check("reset: SW8 clears custom_saved -> DP1 'E'",
          b.seg_chars() == ["E", None, None, None] and b.custom_saved == 0)

    # ---- validation: dirt + head + exit suffice (no apple needed) -----
    b = Board(levels)
    b.press("F4")
    b.press("F2"); b.press("F1")                       # tool 1 (dirt) at (10,8)
    b.press("F2"); b.press("R"); b.press("F1")         # tool 2 (exit) at (11,8)
    b.press("F2"); b.press("F2"); b.press("F2")        # tool 5 (head)
    b.press("R"); b.press("R"); b.press("R"); b.press("R")
    b.press("F1")                                      # head at (15,8)
    b.press("F4")
    check("edit: dirt+head+exit without apple passes F4 and starts play",
          b.state == "PLAY" and b.custom_saved == 1 and b.src == 1 and
          b.seg_chars()[0] == "0")

    # ---- unsaved edits are discarded on F5 / re-entry -----------------
    b = Board(levels)
    b.press("F4")
    place = None
    b.press("F2"); b.press("R"); b.press("F1")      # dirt at (11,8)
    check("edit: F1 placed dirt", b.workspace[8][11] == 1)
    b.press("F5")
    check("edit: F5 exits to menu without saving",
          b.state == "MENU" and b.custom_saved == 0)
    b.press("F4")
    check("edit: re-entry starts empty, no restore",
          all(v == 0 for row in b.workspace for v in row) and
          not b.spawn_valid)

    # ---- F3 double press clears the board -----------------------------
    b.press("R")
    b.press("F2")
    b.press("F1")            # tool 1 -> dirt at (11,8)
    b.press("F3")
    check("edit: first F3 arms clear only",
          b.workspace[8][11] == 1)
    b.press("F3")
    check("edit: second F3 within 2 s clears everything",
          all(v == 0 for row in b.workspace for v in row) and
          not b.spawn_valid)
    b.press("F1")            # re-place dirt at (11,8), cursor unchanged
    b.tick(2100)
    b.press("F3")
    b.tick(2100)
    b.press("F3")
    check("edit: F3 pair after 2 s timeout does not clear",
          b.workspace[8][11] == 1)

    # ---- head cannot be placed at x<2 ---------------------------------
    b = Board(levels)
    b.press("F4")
    for _ in range(9):
        b.press("L")          # cursor to (1,8)
    for _ in range(6):
        if b.tool == 5:
            break
        b.press("F2")
    check("edit: tool 5 selected", b.tool == 5)
    b.press("F1")
    check("edit: head at x<2 is refused",
          b.spawn == (10, 8) and b.workspace[8][1] == 0)

    # ---- death / retry / menu -----------------------------------------
    b = Board(levels)
    b.press("F4")
    def set_tool2(tool):
        for _ in range(6):
            if b.tool == tool:
                return
            b.press("F2")
    def go2(x, y):
        while b.cursor[0] < x: b.press("R")
        while b.cursor[0] > x: b.press("L")
        while b.cursor[1] < y: b.press("D")
        while b.cursor[1] > y: b.press("U")
    def place2(x, y, tool):
        go2(x, y); set_tool2(tool); b.press("F1")
    place2(8, 10, 3)      # apple
    place2(12, 10, 2)     # exit
    place2(14, 12, 1)     # dirt (F4 validation requires it)
    place2(5, 5, 5)       # head (5,5), body (4,5),(3,5) floating
    b.press("F4")
    check("edit: second valid custom level saved and playing",
          b.state == "PLAY" and b.custom_saved == 1 and b.core.snk[0] == (5, 5))
    b.press("R")
    check("death: moving off the platform falls out -> DEATH",
          b.state == "DEATH" and b.seg_chars() == ["0", None, "0", "0"])
    b.tick(125)
    check("death: LEDs all off on blink phase", b.led_lit() == 0)
    b.tick(125)
    check("death: LEDs all on on blink phase", b.led_lit() == 0xFFFF)
    b.press("F1")
    check("death: F1 retries the same level",
          b.state == "PLAY" and b.core.snk[0] == (5, 5))
    b.press("R")
    check("death: falls again -> DEATH", b.state == "DEATH")
    b.press("F6")
    check("death: F6 retries the same level",
          b.state == "PLAY" and b.core.snk[0] == (5, 5))
    b.press("F5")
    check("death: F5 returns to menu", b.state == "MENU")

    # ---- built-in win auto-advance ------------------------------------
    b = Board(levels)
    b.set_sw(1)
    b.press("F1")
    b.core = Core(blank(), (5, 5))
    b.core.snk = [(5, 5), (4, 5), (3, 5)]
    b.core.terr[5][6] = 2          # exit right in front of the head
    b.press("R")
    check("win: built-in level win -> WIN", b.state == "WIN")
    b.tick(1600)
    check("win: built-in win auto-loads next level",
          b.state == "PLAY" and b.level == 2)

    # ---- win on level 7 -> menu ---------------------------------------
    b = Board(levels)
    b.set_sw(7)
    b.press("F1")
    b.core = Core(blank(), (5, 5))
    b.core.snk = [(5, 5), (4, 5), (3, 5)]
    b.core.terr[5][6] = 2
    b.press("R")
    b.tick(1600)
    check("win: level 7 win returns to menu", b.state == "MENU")

    # ---- SW1 is the high bit: sw=5 -> level 5 ------------------------
    b = Board(levels)
    b.set_sw(5)
    b.press("F1")
    check("level select: sw=5 loads built-in level 5",
          b.level == 5 and b.state == "PLAY")
    check("level select: DP1 shows 5", b.seg_chars()[0] == "5")


def screenshots(levels):
    out = []
    b = Board(levels)
    b.frame().save(os.path.join(pv.DOCS, "sim_menu.png"))
    out.append(("sim_menu.png", b.seg_chars(), hex(b.led_lit())))

    b.press("F4")
    b.frame().save(os.path.join(pv.DOCS, "sim_editor_default.png"))
    out.append(("sim_editor_default.png", b.seg_chars(), hex(b.led_lit())))

    b = Board(levels)
    b.set_sw(7)
    b.press("F1")
    b.frame().save(os.path.join(pv.DOCS, "sim_play_level7.png"))
    out.append(("sim_play_level7.png", b.seg_chars(), hex(b.led_lit())))

    b = Board(levels)
    b.press("F4")
    b.frame().save(os.path.join(pv.DOCS, "sim_editor_initial.png"))

    b = Board(levels)
    b.set_sw(1)
    b.press("F1")
    b.core = Core(blank(), (5, 5))
    b.core.snk = [(5, 5), (4, 5), (3, 5)]
    b.core.terr[5][6] = 2
    b.press("R")
    b.frame().save(os.path.join(pv.DOCS, "sim_win.png"))
    out.append(("sim_win.png", b.seg_chars(), hex(b.led_lit())))

    b = Board(levels)
    b.set_sw(1)
    b.press("F1")
    b.core = Core(blank(), (5, 12))
    b.core.snk = [(5, 12), (4, 12), (3, 12)]
    b.press("R")
    b.frame().save(os.path.join(pv.DOCS, "sim_death.png"))
    out.append(("sim_death.png", b.seg_chars(), hex(b.led_lit())))
    return out


def main():
    do_shots = "--shots" in sys.argv[1:]
    levels = pv.load_levels()
    core_tests()
    board_tests(levels)
    shots = screenshots(levels) if do_shots else []
    fails = [r for r in RESULTS if not r[1]]
    lines = []
    for name, ok, detail in RESULTS:
        lines.append(("PASS " if ok else "FAIL ") + name +
                     (("  -- " + str(detail)) if detail else ""))
    if do_shots:
        lines.append("")
        lines.append("screenshots:")
        for n, seg, led in shots:
            lines.append("  %s  SEG=%s  LED=%s" % (n, seg, led))
    lines.append("")
    lines.append("TOTAL %d, PASS %d, FAIL %d" %
                 (len(RESULTS), len(RESULTS) - len(fails), len(fails)))
    if do_shots:
        p = os.path.join(pv.DOCS, "fake_board_report.txt")
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        print("wrote", p)
    print(lines[-1])
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
