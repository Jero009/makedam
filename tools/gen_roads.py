#!/usr/bin/env python3
"""Re-export road-straight from its ase source, then soften the band edges:
the solid grass pixels along the outermost columns become a staggered
grass/makadam checker, so junctions with wedge fills fade gradually instead
of showing a hard grass strip. Writes road-straight-h (rotated). Deterministic.

    python3 tools/gen_roads.py
"""
import os
import subprocess
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
TILE = 32


def grass(c):
    r, g, b = c
    return g > r and g > b - 10 and g > 60


def soften(path):
    im = Image.open(path).convert("RGB")
    px = im.load()
    for y in range(TILE):
        for edge in (0, TILE - 1):
            step = 1 if edge == 0 else -1
            x = edge
            run = 0
            while run < 4 and 0 <= x < TILE and grass(px[x, y]):
                # staggered checker: run 0 dashes, run 1 offset dashes,
                # run 2 sparse, run 3+ solid road
                keep = (run == 0 and y % 2 == 0) or \
                       (run == 1 and y % 2 == 1) or \
                       (run == 2 and y % 4 == 0)
                if not keep:
                    road_x = x
                    while 0 <= road_x < TILE and grass(px[road_x, y]):
                        road_x += step
                    if 0 <= road_x < TILE:
                        px[x, y] = px[road_x, y]
                x += step
                run += 1
    im.save(path)
    print("softened", os.path.relpath(path, ROOT))


if __name__ == "__main__":
    src = os.path.join(ASSETS, "road-straight.ase")
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "ase2png.py"), src], check=True)
    straight = os.path.join(ASSETS, "road-straight.png")
    soften(straight)
    im = Image.open(straight).convert("RGB")
    im.transpose(Image.ROTATE_90).save(os.path.join(ASSETS, "road-straight-h.png"))
    print("wrote road-straight-h.png")
