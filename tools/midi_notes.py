# -*- coding: utf-8 -*-
"""midi_notes.py -- detailed note dump for MIDI files."""
import glob
import sys
from midi_info import parse, name


def sec_map(tempos, div):
    # tempos: [(tick, us_per_quarter)]
    tempos = sorted(set(tempos)) or [(0, 500000)]

    def tick2sec(tk):
        sec = 0.0
        prev_t = 0
        us = tempos[0][1]
        for (t, u) in tempos:
            if t > prev_t:
                if tk <= prev_t:
                    break
                sec += (min(tk, t) - prev_t) * us / 1e6 / div
                prev_t = t
                if tk <= t:
                    return sec
            us = u
        if tk > prev_t:
            sec += (tk - prev_t) * us / 1e6 / div
        return sec
    return tick2sec


def main(args):
    files = sorted(glob.glob(args[1] + "/*.mid")) if args and args[0] == "--dir" else args
    for path in files:
        print("=" * 72)
        print(path)
        m = parse(path)
        div = m["div"]
        tempos = [x for t in m["tracks"] for x in t["tempo"]] or [(0, 500000)]
        t2s = sec_map(tempos, div)
        notes = []
        for t in m["tracks"]:
            for (st, dur, p, vel, ch) in t["notes"]:
                notes.append((t2s(st), t2s(st + dur) - t2s(st), p, vel))
        notes.sort()
        print("notes=%d dur=%.2fs" % (len(notes), notes[-1][0] + notes[-1][1] if notes else 0))
        # polyphony
        ev = []
        for (s, d, p, v) in notes:
            ev.append((s, 1)); ev.append((s + d, -1))
        ev.sort()
        cur = mx = 0
        for (_, k) in ev:
            cur += k
            mx = max(mx, cur)
        print("max_polyphony=%d" % mx)
        for (s, d, p, v) in notes[:60]:
            print("  %7.3f  %-4s  dur=%5.3f  vel=%d" % (s, name(p), d, v))
        if len(notes) > 60:
            print("  ... (%d more)" % (len(notes) - 60))


if __name__ == "__main__":
    main(sys.argv[1:])
