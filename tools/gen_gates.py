#!/usr/bin/env python3
"""Regenerate the START/FINISH gate tiles for the horizontal top straight:
road grain horizontal (sampled from road-straight-h), a vertical checker
line through the tile centre and readable horizontal mini-font text.
Deterministic.

The old hand-drawn tiles had a vertical road band; placed on a horizontal
straight (transposed) they showed sideways text. These are drawn for the
horizontal straight directly.

    git rm assets/start-title.ase assets/finish-tile.ase
    python3 tools/gen_gates.py
    python3 tools/png2ase.py assets/start-title.png assets/finish-tile.png
"""
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
TILE = 32

MINI = {  # 3x5 pixel font, letters used by START / FINISH
	"S": ["111", "100", "111", "001", "111"],
	"T": ["111", "010", "010", "010", "010"],
	"A": ["111", "101", "111", "101", "101"],
	"R": ["110", "101", "110", "101", "101"],
	"F": ["111", "100", "111", "100", "100"],
	"I": ["111", "010", "010", "010", "111"],
	"N": ["101", "111", "111", "101", "101"],
	"H": ["101", "101", "111", "101", "101"],
}
WHITE = (233, 233, 226)
DARK = (46, 44, 44)


def gate(text):
	im = Image.open(os.path.join(ASSETS, "road-straight-h.png")).convert("RGB")
	px = im.load()
	rows = [y for y in range(TILE)
			if abs(px[16, y][0] - px[16, y][1]) < 12
			and abs(px[16, y][1] - px[16, y][2]) < 12 and px[16, y][0] > 70]
	top, bot = min(rows), max(rows)
	ty = (top + bot) // 2 - 2  # text rows ty..ty+4
	# checker line across the road, above and below the word
	for y in list(range(top + 1, ty - 1)) + list(range(ty + 5, bot)):
		for x in range(14, 18):
			px[x, y] = WHITE if (x // 2 + y // 2) % 2 == 0 else DARK
	# word, horizontally centred
	tx = (TILE - (len(text) * 4 - 1)) // 2
	for i, ch in enumerate(text):
		g = MINI[ch]
		for ry in range(5):
			for rx in range(3):
				if g[ry][rx] == "1":
					px[tx + i * 4 + rx, ty + ry] = WHITE
	out = os.path.join(ASSETS, ("start-title.png" if text == "START" else "finish-tile.png"))
	im.save(out)
	print("wrote", os.path.relpath(out, ROOT))


if __name__ == "__main__":
	gate("START")
	gate("FINISH")
