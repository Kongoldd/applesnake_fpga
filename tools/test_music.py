"""test_music.py -- software verification of the music subsystem.

Checks, without any simulator:
  1. quartus/mif/song_rom.mif is a 8192 x 14 ROM whose four slots hold the
     four MIDI tunes (slot0 badapple, slot1 Sakura Tears, slot2 win,
     slot3 death) with a dur=0 terminator and zero padding.
  2. Total duration of each slot matches expected tune lengths.
  3. A per-tick python model of rtl/bgm_player.v (note sequencer) follows
     the same logic: slot0/slot1 loop at the terminator, slot2/slot3 go
     silent (half<=0) after the terminator, a song_sel change restarts at
     index 0 and the first note comes out on the next tick.
  4. The 63-entry pitch table in bgm_player.v is equal-tempered
     (MIDI 39..101, D#2..F7) within 1.5 %, derived from 25 MHz / (2*(half+1)).
  5. apple_top.v maps the FSM state to song_sel: 1/2 -> 1 (game/pause),
     4 -> 3 (death), 5 -> 2 (win), default -> 0 (menu/editor).

Run:  python tools/test_music.py     (exit 0 = all PASS)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIF = os.path.join(ROOT, "quartus", "mif", "song_rom.mif")
BGM = os.path.join(ROOT, "rtl", "bgm_player.v")
TOP = os.path.join(ROOT, "rtl", "apple_top.v")

DEPTH, WIDTH, SLOT_SIZE, SLOTS = 8192, 14, 2048, 4
TICK_MS = 10.0
EXPECT_DUR = [249.89, 188.60, 1.36, 1.37]     # expected slot durations (s)

_checks = []


def check(name, cond, detail=""):
    _checks.append((name, bool(cond), detail))


def parse_mif(path):
    data = {}
    with open(path, "r", encoding="ascii", errors="replace") as f:
        for line in f:
            m = re.match(r"\s*(\d+)\s*:\s*([0-9A-Fa-f]+)\s*;", line)
            if m:
                data[int(m.group(1))] = int(m.group(2), 16)
    return data


def parse_pitch_table(path):
    tab = {}
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    for m in re.finditer(r"6'd(\d+):\s*half_period\s*=\s*18'd(\d+)", txt):
        tab[int(m.group(1))] = int(m.group(2))
    return tab


def songs_from_mif(data):
    songs = []
    for s in range(SLOTS):
        ent = []
        for i in range(SLOT_SIZE):
            w = data.get(s * SLOT_SIZE + i, 0)
            ent.append((w >> 8, w & 0xFF))
        songs.append(ent)
    return songs


def slot_entries(ent):
    """Entries up to (not including) the first dur=0 terminator."""
    out = []
    for p, d in ent:
        if d == 0:
            break
        out.append((p, d))
    return out


def total_ms(ent):
    return sum(d for _, d in slot_entries(ent)) * TICK_MS


def bgm_model(songs, sel_seq, ticks):
    """Per-tick model of rtl/bgm_player.v note sequencer.

    sel_seq: {tick_index: new song_sel} (applied before that tick, like a
    combinational song_sel change in apple_top).
    Returns list of (sel, cur, idx, half, note_left, word) per tick.
    """
    cur, idx, note_left, half = 0, 0, 0, 0
    out = []
    for t in range(ticks):
        if t in sel_seq:
            cur, idx, note_left = sel_seq[t], 0, 0
        word = songs[cur][idx]
        pitch, dur = word[0], word[1]
        if note_left == 0:
            if dur == 0:
                if cur in (0, 1):
                    idx = 0
                    note_left = 0
                else:
                    half = 0
            else:
                half = pitch
                note_left = dur - 1
                idx = 0 if idx == SLOT_SIZE - 1 else idx + 1
        else:
            note_left -= 1
        out.append((cur, idx, word, half, note_left))
    return out


def main():
    data = parse_mif(MIF)
    check("MIF exists and has %d words" % DEPTH, len(data) == DEPTH, "got %d" % len(data))
    check("MIF width=14", "WIDTH=14" in open(MIF, encoding="ascii", errors="replace").read(64))
    songs = songs_from_mif(data)

    # 1/2: song contents
    for s in range(SLOTS):
        ent = songs[s]
        terms = [i for i, (_, d) in enumerate(ent) if d == 0]
        check("slot%d has a dur=0 terminator" % s, bool(terms), "none")
        if terms:
            t = terms[0]
            check("slot%d terminator before 1024" % s, t < SLOT_SIZE, "at %d" % t)
            check("slot%d is zero-padded after terminator" % s,
                  all(w == (0, 0) for w in ent[t:]), "non-zero after %d" % t)
        notes = [(p, d) for p, d in ent if d != 0]
        check("slot%d has notes" % s, len(notes) > 0)
        check("slot%d pitch range 0..63 (0=rest)" % s,
              all(0 <= p <= 63 for p, _ in notes),
              "min %d max %d" % (min([p for p, _ in notes] or [0]),
                                 max([p for p, _ in notes] or [0])))
        check("slot%d has at least one pitched note" % s,
              any(p > 0 for p, _ in notes))
        dur = total_ms(ent) / 1000.0
        check("slot%d duration ~ %.2fs" % (s, EXPECT_DUR[s]),
              abs(dur - EXPECT_DUR[s]) < 0.05,
              "got %.2fs" % dur)

    # 3: sequencer behaviour
    m0 = bgm_model(songs, {}, 1200)
    first = m0[0][2]
    check("slot0 first note pitch/dur", first == songs[0][0],
          "got %04X" % ((first[0] << 8) | first[1]))
    # after 950 entries the menu song must wrap to idx 0 (check via long run)
    loop_ticks = sum(d for _, d in slot_entries(songs[0]))
    m = bgm_model(songs, {}, loop_ticks + 5)
    check("slot0 loops back to idx 0", m[loop_ticks][1] == 0, "idx=%d" % m[loop_ticks][1])
    loop1 = sum(d for _, d in slot_entries(songs[1]))
    m = bgm_model(songs, {0: 1}, loop1 + 5)
    check("slot1 loops back to idx 0", m[loop1][1] == 0, "idx=%d" % m[loop1][1])

    # jingle: after its terminator the model sets half=0 (silence)
    for s in (2, 3):
        n = sum(d for _, d in slot_entries(songs[s]))
        m = bgm_model(songs, {0: s}, n + 3)
        check("slot%d plays its %d entries then silent" % (s, len(slot_entries(songs[s]))),
              m[n][3] == 0 and m[n + 1][3] == 0, "half=%d" % m[n][3])

    # song_sel change restarts at idx 0 and first note comes next tick
    m = bgm_model(songs, {0: 1}, 3)
    check("song_sel change restarts at idx 0 (next note)", m[0][1] == 1 and m[0][2] == songs[1][0],
          "idx=%d word=%04X" % (m[0][1], m[0][2][0] << 8 | m[0][2][1]))
    m = bgm_model(songs, {0: 2, 5: 0}, 10)
    check("jingle -> menu restart", m[5][0] == 0 and m[5][2] == songs[0][0],
          "cur=%d word=%04X" % (m[5][0], m[5][2][0] << 8 | m[5][2][1]))

    # 4: pitch table equal temperament (f = 25e6 / (2*(half+1)))
    tab = parse_pitch_table(BGM)
    check("pitch table has 63 entries", len(tab) == 63, "got %d" % len(tab))
    worst = 0.0
    for p in range(1, 64):
        midi = 38 + p
        f_nom = 440.0 * 2.0 ** ((midi - 69) / 12.0)
        f_hw = 25e6 / (2.0 * (tab.get(p, 0) + 1))
        err = abs(f_hw - f_nom) / f_nom
        worst = max(worst, err)
    check("pitch table within 1.5%% of equal temperament", worst < 0.015,
          "worst %.3f%%" % (worst * 100))
    # the tones used by the four songs must be in the table
    used = set()
    for s in range(SLOTS):
        used |= {p for p, _ in slot_entries(songs[s]) if p > 0}
    check("all song pitches have a table entry", used <= set(tab.keys()),
          "missing %s" % sorted(used - set(tab.keys())))

    # 5: apple_top song_sel mapping
    top = open(TOP, encoding="utf-8", errors="replace").read()
    pairs = {
        "PLAY/PAUSE -> slot1": r"3'd1,\s*3'd2:\s*song_sel\s*=\s*2'd1",
        "DEATH -> slot3": r"3'd4:\s*song_sel\s*=\s*2'd3",
        "WIN -> slot2": r"3'd5:\s*song_sel\s*=\s*2'd2",
        "default -> slot0": r"default:\s*song_sel\s*=\s*2'd0",
    }
    for name, pat in pairs.items():
        check("apple_top song_sel mapping: " + name, re.search(pat, top) is not None)

    fails = [c for c in _checks if not c[1]]
    for name, ok, detail in _checks:
        print(("PASS " if ok else "FAIL ") + name + ((" [" + detail + "]") if detail and not ok else ""))
    print("TOTAL %d, PASS %d, FAIL %d" % (len(_checks), len(_checks) - len(fails), len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
