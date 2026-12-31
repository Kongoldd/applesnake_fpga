# -*- coding: utf-8 -*-
"""midi2song.py -- convert the four MIDI tunes into the song ROM MIF.

Song ROM format (rtl/song_rom.v, MegaWizard altsyncram):
    WIDTH = 14, DEPTH = 8192 = 4 songs x 2048 entries
    addr  = {song[1:0], idx[10:0]}
    data  = {pitch[5:0], dur[7:0]}  (dur in 10 ms ticks; dur 0 = end marker)
    pitch = 0 rest, 1..63 -> MIDI 39..101 (pitch = midi - 38)

Song slots:
    0  menu / editor  <- badapple single-track MIDI (channel 0)
    1  game / pause   <- Sakura Tears single-track MIDI (channel 0)
    2  win            <- 成功.mid
    3  death          <- 失败.mid

Melody extraction: notes are filtered by MIDI channel, grouped when onsets
are within 30 ms, and the highest note of each group is taken (voice="top",
only pitches >= bound) or the lowest (voice="low", only pitches <= bound).
Each selected note becomes one entry; gaps >= 20 ms become rest entries
(pitch 0).  Durations > 2.55 s are split.

Run:  python tools/midi2song.py            (writes MIF + WAV previews + report)
"""
import glob
import os
import sys
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from midi_info import parse, name            # noqa: E402
from midi_notes import sec_map              # noqa: E402

ROOT = os.path.join(HERE, "..")
MIF_OUT = os.path.join(ROOT, "quartus", "mif", "song_rom.mif")
PREVIEW_DIR = os.path.join(ROOT, "docs", "music_preview")
REPORT = os.path.join(PREVIEW_DIR, "report.md")

MIDI_DIR = os.environ.get("APPLESNAKE_MIDI_DIR", os.path.join(ROOT, "assets", "midi"))
SONG_DEFS = [
    # slot, file (glob ok), voice, pitch bound, channel (None = all),
    # wav name
    (0, "*badapple*.mid", "top", 0, 0, "badapple"),
    (1, "*Sakura Tears*.mid", "top", 0, 0, "sakura_tears"),
    (2, "成功.mid", "top", 60, None, "成功"),
    (3, "失败.mid", "low", 60, None, "失败"),
]

PITCH_BASE = 38          # pitch = midi - 38  (1 = D#2, 63 = F7)
NOTES_PER_SONG = 2048
TICK_MS = 10


def resolve(pattern):
    path = os.path.join(MIDI_DIR, pattern)
    if "*" in pattern:
        hits = sorted(glob.glob(path))
        if not hits:
            raise SystemExit("MIDI not found: " + pattern)
        return hits[0]
    return path


def pitch_of(midi):
    return max(1, min(63, midi - PITCH_BASE))


def midi_of(pitch):
    return pitch + PITCH_BASE


def half_period(pitch):
    if pitch <= 0:
        return 0
    f = 440.0 * (2.0 ** ((midi_of(pitch) - 69) / 12.0))
    return int(round(12_500_000.0 / f))


def load_notes(path, chan=None):
    m = parse(path)
    div = m["div"]
    tempos = [x for t in m["tracks"] for x in t["tempo"]] or [(0, 500000)]
    t2s = sec_map(tempos, div)
    notes = []
    for t in m["tracks"]:
        for (st, dur, p, vel, ch) in t["notes"]:
            if chan is not None and ch != chan:
                continue
            notes.append((t2s(st), t2s(st + dur) - t2s(st), p))
    notes.sort()
    return notes


def extract(path, voice, bound, chan):
    notes = load_notes(path, chan)
    if not notes:
        return [], 0.0
    groups = []
    for n in notes:
        if groups and n[0] - groups[-1][0][0] <= 0.030:
            groups[-1].append(n)
        else:
            groups.append([n])
    sel = []
    for g in groups:
        if voice == "top":
            cand = [x for x in g if x[2] >= bound]
            pick = max(cand, key=lambda x: x[2]) if cand else None
        else:
            cand = [x for x in g if x[2] <= bound]
            pick = min(cand, key=lambda x: x[2]) if cand else None
        if pick:
            sel.append(pick)
    if not sel:
        return [], 0.0
    last_end = max(x[0] + x[1] for x in notes)
    entries = []
    first = int(round(sel[0][0] / 0.01))
    if first >= 2:
        entries.append((0, first))
    for i, (st, dur, p) in enumerate(sel):
        start = int(round(st / 0.01))
        end = int(round((st + dur) / 0.01))
        nxt = int(round(sel[i + 1][0] / 0.01)) if i + 1 < len(sel) else None
        if end <= start:
            end = start + 1
        if nxt is not None and end > nxt:
            end = nxt
        d = end - start
        if nxt is not None:
            gap = nxt - end
            if 0 <= gap < 2:
                d += gap
                end = nxt
        entries.append((pitch_of(p), d))
        if nxt is not None and nxt > end:
            entries.append((0, nxt - end))
    # split long durations
    out = []
    for p, d in entries:
        while d > 255:
            out.append((p, 255))
            d -= 255
        if d > 0:
            out.append((p, d))
    return out, last_end


def emit_mif(seqs):
    words = [0] * (len(seqs) * NOTES_PER_SONG)
    for slot, entries in enumerate(seqs):
        base = slot * NOTES_PER_SONG
        for i, (p, d) in enumerate(entries[:NOTES_PER_SONG]):
            words[base + i] = ((p & 0x3F) << 8) | (d & 0xFF)
    lines = ["WIDTH=14;", "DEPTH=%d;" % len(words), "ADDRESS_RADIX=UNS;",
             "DATA_RADIX=HEX;", "CONTENT BEGIN"]
    for i, w in enumerate(words):
        lines.append("%d : %04X;" % (i, w & 0x3FFF))
    lines.append("END;")
    os.makedirs(os.path.dirname(MIF_OUT), exist_ok=True)
    with open(MIF_OUT, "w", encoding="ascii") as f:
        f.write("\n".join(lines) + "\n")
    return [sum(1 for w in words[s * NOTES_PER_SONG:(s + 1) * NOTES_PER_SONG] if w)
            for s in range(len(seqs))]


def render_wav(entries, path, rate=22050):
    """Square wave from the same entries the ROM stores."""
    frames = bytearray()
    for p, d in entries:
        n = int(round(d * TICK_MS / 1000.0 * rate))
        if p == 0:
            frames.extend(b"\x80" * n)
            continue
        hp = half_period(p)
        acc = 0
        lvl = 255
        for _ in range(n):
            if acc >= hp:
                acc -= hp
                lvl = 255 - lvl
            acc += 25_000_000 // rate
            frames.append(lvl)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "w") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(rate)
        w.writeframes(bytes(frames))


def main():
    seqs = []
    report = ["# MIDI -> song_rom MIF report", "",
              "ROM: 4 songs x 2048 entries, 14 bit {pitch[5:0], dur[7:0]}, "
              "10 ms per tick; pitch 0 = rest/end, pitch = MIDI - 38 (1 = D#2..63 = F7).",
              "Slots: 0 menu/editor = badapple, 1 game/pause = Sakura Tears, "
              "2 win = 成功, 3 death = 失败.", ""]
    for slot, fn, voice, bound, chan, wavname in SONG_DEFS:
        path = resolve(fn)
        res = extract(path, voice, bound, chan)
        entries, last_end = res if isinstance(res, tuple) else (res, 0.0)
        entries = entries[:NOTES_PER_SONG]
        seqs.append(entries)
        total = sum(d for _, d in entries) * TICK_MS / 1000.0
        ps = [p for p, _ in entries if p]
        rng = "%s..%s" % (name(midi_of(min(ps))), name(midi_of(max(ps)))) if ps else "-"
        notes = sum(1 for p, _ in entries if p)
        wav = os.path.join(PREVIEW_DIR, wavname + ".wav")
        render_wav(entries, wav)
        report.append("## slot %d  %s" % (slot, os.path.basename(path)))
        report.append("- voice=%s (pitch bound %s = %s, channel %s), source length %.2fs"
                      % (voice, bound, name(bound), chan, last_end))
        report.append("- entries=%d (notes=%d, rests=%d), loop length %.2fs, range %s"
                      % (len(entries), notes, len(entries) - notes, total, rng))
        report.append("- first note: %s; last entries: %s"
                      % (name(midi_of(ps[0])) if ps else "-",
                         ", ".join("R%d" % d if p == 0 else "%s/%d" % (name(midi_of(p)), d)
                                   for p, d in entries[-6:])))
        report.append("")
    counts = emit_mif(seqs)
    report.append("MIF written: %s" % os.path.normpath(MIF_OUT))
    report.append("entries per slot: %s (limit %d)" % (counts, NOTES_PER_SONG))
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(report) + "\n")
    print("\n".join(report))


if __name__ == "__main__":
    main()
