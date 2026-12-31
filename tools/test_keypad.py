# test_keypad.py -- cycle-accurate Python model of rtl/keypad_4x4.v
# Mirrors the Verilog line by line (1 kHz row scan @ 25 MHz, per-key 3-sample
# debounce, 1-clock kp_edge pulse) and runs a set of behavioural checks
# against a simulated 4x4 key matrix.
#
# Usage: python tools/test_keypad.py
import sys

CLK_MHZ = 25
CYCLES_PER_MS = CLK_MHZ * 1000          # 25000
TICK_AT = 24999                          # scan_cnt == 24999 -> tick


class Keypad4x4:
    """Exact model of rtl/keypad_4x4.v (pre-update comb, posedge update)."""
    def __init__(self):
        self.reset()

    def reset(self):
        self.scan_cnt = 0
        self.row_i = 0
        self.pressed = 0
        self.kp_edge = 0
        self.dbc = [0] * 16

    # combinational outputs as seen *before* the clock edge
    def row(self):
        return (~(1 << self.row_i)) & 0xF

    def tick(self):
        return self.scan_cnt == TICK_AT

    def step(self, keys):
        """One posedge of clk25. keys = set of (row, col) currently pressed."""
        tickv = self.tick()
        # cur = ~col_in : column c reads 0 when the driven row's key (row_i,c)
        # is pressed (pressed pulls the line low, pull-up otherwise)
        cur = 0
        for c in range(4):
            if (self.row_i, c) in keys:
                cur |= 1 << c
        self.kp_edge = 0
        if tickv:
            self.scan_cnt = 0
            for k in range(4):
                idx = (self.row_i << 2) | k
                bit = (cur >> k) & 1
                pbit = (self.pressed >> idx) & 1
                if bit != pbit:
                    if self.dbc[idx] == 2:
                        if bit:
                            self.pressed |= (1 << idx)
                            self.kp_edge |= (1 << idx)
                        else:
                            self.pressed &= ~(1 << idx)
                        self.dbc[idx] = 0
                    else:
                        self.dbc[idx] += 1
                else:
                    self.dbc[idx] = 0
            self.row_i = (self.row_i + 1) & 3
        else:
            self.scan_cnt += 1


def advance(kp, keys, ms):
    """Advance the model ms milliseconds, recording kp_edge pulses.
    Returns (pulses, rows): pulses[index] = list of [start_cycle, width]."""
    pulses = {}
    open_pulse = {}
    rows = []
    cyc = 0
    for _ in range(ms * CYCLES_PER_MS):
        if kp.tick():
            rows.append(kp.row())
        kp.step(keys)
        cyc += 1
        e = kp.kp_edge
        for i in range(16):
            if e & (1 << i):
                if i in open_pulse:
                    open_pulse[i][1] += 1
                else:
                    p = [cyc, 1]
                    open_pulse[i] = p
                    pulses.setdefault(i, []).append(p)
            else:
                open_pulse.pop(i, None)
    return pulses, rows


def main():
    fails = []

    def check(cond, msg):
        print(("PASS  " if cond else "FAIL  ") + msg)
        if not cond:
            fails.append(msg)

    # ---- T1: reset state + row scan order ----------------------------
    kp = Keypad4x4()
    rows = set()
    for _ in range(4 * CYCLES_PER_MS):
        if kp.tick():
            rows.add(kp.row())
        kp.step(set())
    check(rows == {0b1110, 0b1101, 0b1011, 0b0111},
          "T1 row scan cycles through 1110/1101/1011/0111 (one-hot low)")
    check(len(rows) == 4, "T1 all four rows driven within 4 ms")

    # ---- T2: single press -> exactly one 1-clock pulse ---------------
    kp = Keypad4x4()
    key = {(0, 1)}                  # printed key 2 on a standard matrix
    advance(kp, set(), 3)           # settle
    edges, _ = advance(kp, key, 20) # press and hold
    n = len(edges.get(1, []))
    check(n == 1, "T2 key (0,1) press gives exactly one kp_edge pulse")
    if n == 1:
        t_press_ms = edges[1][0][0] / CYCLES_PER_MS
        check(8.0 <= t_press_ms <= 12.5,
              "T2 debounce latency %.2f ms in [8,12.5] ms" % t_press_ms)
        check(edges[1][0][1] == 1,
              "T2 kp_edge is exactly one clock wide (got %d)" % edges[1][0][1])
    check((kp.pressed >> 1) & 1 == 1, "T2 pressed[1] latched high")

    # ---- T3: hold produces no repeat ---------------------------------
    edges, _ = advance(kp, key, 50)
    check(1 not in edges, "T3 no repeat pulse while key is held 50 ms")

    # ---- T4: release -> pressed clears, no edge ----------------------
    edges, _ = advance(kp, set(), 20)
    check(edges == {}, "T4 release produces no kp_edge")
    check(kp.pressed == 0, "T4 pressed clears after release")

    # ---- T5: two keys pressed together -------------------------------
    kp = Keypad4x4()
    key = {(0, 1), (3, 2)}          # idx 1 and idx 14
    edges, _ = advance(kp, key, 25)
    check(1 in edges and 14 in edges,
          "T5 simultaneous keys give independent pulses (idx 1 & 14)")
    check(len(edges.get(1, [])) == 1 and len(edges.get(14, [])) == 1,
          "T5 one pulse per key")

    # ---- T6: short glitch is rejected --------------------------------
    kp = Keypad4x4()
    key = {(0, 1)}
    edges, _ = advance(kp, key, 2)   # 2 ms < 3 samples * 4 ms
    edges2, _ = advance(kp, set(), 20)
    check(edges == {} and edges2 == {}, "T6 2 ms glitch produces no pulse")
    check(kp.pressed == 0, "T6 glitch rejected by debounce")

    print()
    if fails:
        print("KEYPAD TEST: %d FAILED" % len(fails))
        sys.exit(1)
    print("KEYPAD TEST: ALL PASS")


if __name__ == "__main__":
    main()
