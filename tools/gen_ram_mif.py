# -*- coding: utf-8 -*-
"""
gen_ram_mif.py -- generate all-zero MIFs for the two RAM blocks.

  terrain_ram.mif : 512 x 3 bit (cell index 0..335 used, rest zero)
  custom_ram.mif  : 512 x 3 bit (editor-saved custom level)
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
MIF_DIR = os.path.join(os.path.dirname(HERE), "quartus", "mif")

DEPTH = 512
WIDTH = 3


def write_zero_mif(name, comment):
    path = os.path.join(MIF_DIR, name)
    os.makedirs(MIF_DIR, exist_ok=True)
    lines = ["-- %s" % comment,
             "WIDTH=%d;" % WIDTH, "DEPTH=%d;" % DEPTH,
             "ADDRESS_RADIX=UNS;", "DATA_RADIX=UNS;", "CONTENT BEGIN"]
    for i in range(DEPTH):
        lines.append("%d : 0;" % i)
    lines.append("END;")
    with open(path, "w", encoding="ascii", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")
    print("wrote", path)


def main():
    write_zero_mif("terrain_ram.mif", "terrain_ram.mif : 512 x 3 bit, cell index = y*21+x")
    write_zero_mif("custom_ram.mif", "custom_ram.mif : 512 x 3 bit, custom level storage")


if __name__ == "__main__":
    main()
