# -*- coding: utf-8 -*-
"""midi_info.py -- minimal Standard MIDI File parser + summary printer."""
import struct
import sys

NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]


def name(n):
    return "%s%d" % (NOTE_NAMES[n % 12], n // 12 - 1)


def read_vlq(d, i):
    v = 0
    while True:
        b = d[i]; i += 1
        v = (v << 7) | (b & 0x7F)
        if not (b & 0x80):
            return v, i


def parse(path):
    d = open(path, "rb").read()
    assert d[:4] == b"MThd", path
    hlen = struct.unpack(">I", d[4:8])[0]
    fmt, ntrks, div = struct.unpack(">HHH", d[8:14])
    i = 8 + hlen
    tracks = []
    for t in range(ntrks):
        assert d[i:i + 4] == b"MTrk", (path, i)
        tlen = struct.unpack(">I", d[i + 4:i + 8])[0]
        i += 8
        end = i + tlen
        tick = 0
        status = 0
        notes = []
        tempo = []
        active = {}
        while i < end:
            dt, i = read_vlq(d, i)
            tick += dt
            b = d[i]
            if b & 0x80:
                status = b; i += 1
            if status == 0xFF:
                mtype = d[i]; i += 1
                mlen, i = read_vlq(d, i)
                mdata = d[i:i + mlen]; i += mlen
                if mtype == 0x51:
                    tempo.append((tick, int.from_bytes(mdata, "big")))
                if mtype == 0x2F:
                    break
            elif status in (0xF0, 0xF7):
                mlen, i = read_vlq(d, i)
                i += mlen
            elif status & 0xF0 == 0xC0 or status & 0xF0 == 0xD0:
                i += 1
            else:
                a = d[i]; c = d[i + 1]; i += 2
                hi = status & 0xF0
                if hi == 0x90 and c > 0:
                    active[(status & 0x0F, a)] = (tick, c)
                elif hi == 0x80 or (hi == 0x90 and c == 0):
                    key = (status & 0x0F, a)
                    if key in active:
                        st, vel = active.pop(key)
                        notes.append((st, tick - st, a, vel, key[0]))
        tracks.append({"notes": notes, "tempo": tempo})
        i = end
    return {"fmt": fmt, "div": div, "tracks": tracks}


def main(paths):
    for p in paths:
        m = parse(p)
        print("=" * 70)
        print(p, "fmt=%d div=%d tracks=%d" % (m["fmt"], m["div"], len(m["tracks"])))
        div = m["div"]
        for ti, t in enumerate(m["tracks"]):
            notes = t["notes"]
            if not notes:
                print("  track %d: no notes, tempo=%s" % (ti, t["tempo"][:3]))
                continue
            pitches = [n[2] for n in notes]
            chans = sorted(set(n[4] for n in notes))
            # tempo map: ticks -> seconds
            tmap = [(0, 500000)] + sorted(t["tempo"])
            # merge all tempo events
            def tick2sec(tk):
                sec = 0.0
                prev = 0
                us = 500000
                for (tt, u) in [x for x in sorted(set(tmap)) if x[0] > 0] or []:
                    pass
                return sec
            print("  track %d: notes=%d pitch=%s..%s chans=%s tempo=%s"
                  % (ti, len(notes), name(min(pitches)), name(max(pitches)),
                     chans, t["tempo"][:3]))
        # global tempo list
        gt = sorted(set(x for t in m["tracks"] for x in t["tempo"]))
        print("  tempos:", gt[:8])
        all_notes = sorted([n for t in m["tracks"] for n in t["notes"]])
        if all_notes:
            pitches = [n[2] for n in all_notes]
            print("  ALL: notes=%d pitch=%s..%s end_tick=%d" % (
                len(all_notes), name(min(pitches)), name(max(pitches)),
                max(n[0] + n[1] for n in all_notes)))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--dir":
        import glob
        args = sorted(glob.glob(args[1] + "/*.mid"))
    main(args)
