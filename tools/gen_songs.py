# -*- coding: utf-8 -*-
"""gen_songs.py -- song ROM MIF generator (built-in fallback tunes).

Writes quartus/mif/song_rom.mif, the initialization file of the
MegaWizard altsyncram ROM rtl/song_rom.v (8192 x 14 bit):
    addr = {song[1:0], idx[10:0]}  (2048 entries per song)
    data = {pitch[5:0], dur[7:0]} (14 bit, HEX in the MIF)
  pitch: 0 = rest, 1..63 = MIDI 39..101 = D#2..F7 (pitch = midi - 38)
  dur  : note length in 10 ms units (0 = end marker)

Default: the MIF is written ALL ZERO (no notes = silence).
Pass --songs to fill the MIF with the built-in tunes below.
For the real game music use tools/midi2song.py (the four real tunes from the
user's MIDI files) -- it writes the same MIF file.

Songs (--songs):
  0 menu  -- Twinkle Twinkle Little Star (public domain), loops
  1 game  -- Ode to Joy, first phrase (public domain), loops
  2 win   -- rising arpeggio C5 E5 G5 C6, one-shot
  3 death -- descending G4 E4 C4, one-shot

Run:  python tools/gen_songs.py            (all-zero MIF, default)
      python tools/gen_songs.py --songs    (built-in tunes)
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "quartus", "mif", "song_rom.mif")

MIDI = {"C4": 60, "D4": 62, "E4": 64, "F4": 65, "G4": 67, "A4": 69, "B4": 71,
        "C5": 72, "D5": 74, "E5": 76, "F5": 77, "G5": 79, "A5": 81, "B5": 83,
        "C6": 84, "-": 0}


def pitch_of(note):
    if note == "-":
        return 0
    return MIDI[note] - 38


# (note, length in 10 ms units)
MENU = [("C4", 50), ("C4", 50), ("G4", 50), ("G4", 50), ("A4", 50), ("A4", 50),
        ("G4", 100), ("F4", 50), ("F4", 50), ("E4", 50), ("E4", 50),
        ("D4", 50), ("D4", 50), ("C4", 100)]
GAME = [("E4", 35), ("E4", 35), ("F4", 35), ("G4", 35), ("G4", 35), ("F4", 35),
        ("E4", 35), ("D4", 35), ("C4", 35), ("C4", 35), ("D4", 35), ("E4", 35),
        ("E4", 70), ("D4", 35), ("D4", 70)]
WIN = [("C5", 25), ("E5", 25), ("G5", 25), ("C6", 50)]
DEATH = [("G4", 40), ("E4", 40), ("C4", 80)]

SONGS = [MENU, GAME, WIN, DEATH]
NOTES_PER_SONG = 2048
WORDS = 4 * NOTES_PER_SONG


def build_words(fill_songs):
    words = [0] * WORDS
    if fill_songs:
        for s, notes in enumerate(SONGS):
            for i in range(NOTES_PER_SONG):
                if i < len(notes):
                    name, dur = notes[i]
                    words[s * NOTES_PER_SONG + i] = (pitch_of(name) << 8) | (dur & 0xFF)
                # else: stays 0 (end marker)
    return words


def main():
    fill_songs = "--songs" in sys.argv[1:]
    words = build_words(fill_songs)
    lines = ["WIDTH=14;", "DEPTH=%d;" % WORDS, "ADDRESS_RADIX=UNS;",
             "DATA_RADIX=HEX;", "CONTENT BEGIN"]
    for i, w in enumerate(words):
        lines.append("%d : %04X;" % (i, w & 0x3FFF))
    lines.append("END;")
    open(OUT, "w", encoding="ascii").write("\n".join(lines) + "\n")
    print("wrote", OUT, "(%d notes)" % sum(1 for w in words if w),
          "-- all zero (silence)" if not any(words) else "-- built-in songs")


if __name__ == "__main__":
    main()
