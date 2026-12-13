#!/usr/bin/env python3
"""Regenerate the top-down tree/bush/tuft sprites (tree-1, tree-2, bush-1,
tuft-1). Deterministic: fixed seed. Palette stays in the game's yellow-green
family but sits darker than the grass so canopies read against it. Canopies
get a 1px outline, NW light / SE shade, clustered leaf texture and a baked
soft ground shadow; tree-2 is a pine seen from above so the two tree kinds
are distinguishable at a glance.

Run from the repo root, then rebuild the .ase sources:
    git rm assets/tree-1.ase assets/tree-2.ase   # png2ase refuses overwrite
    python3 tools/gen_trees.py
    python3 tools/png2ase.py assets/tree-1.png assets/tree-2.png \
        assets/bush-1.png assets/tuft-1.png
"""
import math
import os
import random

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
S = 32
random.seed(7)

# canopy palette: darker than grass (75,105,47) so trees pop
DEEP = (44, 62, 28)
SHADE = (56, 80, 34)
MID = (66, 94, 40)
LIGHT = (78, 110, 46)
BRIGHT = (90, 126, 52)
BLADE = (102, 142, 58)   # tuft blades / brightest leaf specks
FLOWER_W = (240, 236, 220)
FLOWER_Y = (240, 210, 80)
SHADOW = (0, 0, 0, 74)


def save(im, name):
    im.save(os.path.join(ASSETS, name))
    print("wrote", name)


def dithered_shadow(im, cx, cy, rx, ry):
    """Flat translucent ground shadow with a checkerboard-faded rim."""
    px = im.load()
    for y in range(S):
        for x in range(S):
            d = math.hypot((x - cx) / rx, (y - cy) / ry)
            if d < 0.82:
                px[x, y] = _over(px[x, y], SHADOW)
            elif d < 1.0 and (x + y) % 2 == 0:
                px[x, y] = _over(px[x, y], SHADOW)


def _over(dst, src):
    a = src[3] / 255.0
    return tuple(round(src[i] * a + dst[i] * (1 - a)) for i in range(3)) + (255,)


def clusters(im, cx, cy, r, count, color, lo=2, hi=4, towards=None):
    """Leaf texture: small solid blobs clustered on one side of the canopy."""
    px = im.load()
    placed = 0
    while placed < count:
        ang = random.uniform(0, 2 * math.pi)
        rad = math.sqrt(random.random()) * (r - 2)
        x = cx + math.cos(ang) * rad
        y = cy + math.sin(ang) * rad
        if towards is not None:
            if (x - cx) * towards[0] + (y - cy) * towards[1] < 0:
                continue
        w = random.randint(lo, hi)
        h = random.randint(2, 3)
        x0, y0 = int(x), int(y)
        for dy in range(h):
            for dx in range(w):
                xx, yy = x0 + dx, y0 + dy
                if math.hypot(xx - cx, yy - cy) < r - 1 and 0 <= xx < S and 0 <= yy < S:
                    px[xx, yy] = color
        placed += 1


def gen_tree1():
    """Round leafy canopy: outline, NW light, SE shade, baked shadow."""
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = im.load()
    cx, cy, r = 14.5, 13.5, 12.0
    for y in range(S):
        for x in range(S):
            d = math.hypot(x - cx, y - cy) + random.uniform(-0.6, 0.6)
            if d > r + 0.9:
                continue
            if d > r - 0.7:
                px[x, y] = DEEP
                continue
            # NW bright -> SE dark along the (1,1) direction
            t = ((x - cx) + (y - cy)) / (2 * r)  # -1 NW .. 1 SE
            if t < -0.45:
                base = LIGHT
            elif t < 0.15:
                base = MID
            elif t < 0.65:
                base = SHADE
            else:
                base = DEEP
            px[x, y] = base
    clusters(im, cx, cy, r, 9, BRIGHT, towards=(-1, -1))
    clusters(im, cx, cy, r, 9, SHADE, towards=(1, 1))
    for _ in range(3):  # depth holes
        ang, rad = random.uniform(0, 6.28), random.uniform(0, r - 4)
        px[int(cx + math.cos(ang) * rad), int(cy + math.sin(ang) * rad)] = DEEP
    dithered_shadow(im, cx + 4, cy + 4, r + 1, r - 2)
    save(im, "tree-1.png")


def gen_tree2():
    """Pine from above: jagged layered star with dark spoke valleys."""
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = im.load()
    cx, cy, r = 14.5, 13.5, 13.0

    def radius(theta):
        return r - 4.2 * abs(math.sin(2.5 * theta))  # 5 lobes

    for y in range(S):
        for x in range(S):
            ang = math.atan2(y - cy, x - cx)
            d = math.hypot(x - cx, y - cy) + random.uniform(-0.5, 0.5)
            rr = radius(ang)
            if d > rr + 0.6:
                continue
            if d > rr - 0.8:
                px[x, y] = DEEP
            elif d > 0.72 * r:
                px[x, y] = SHADE
            elif d > 0.42 * r:
                px[x, y] = MID
            else:
                px[x, y] = LIGHT
    for k in range(5):  # spoke valleys between the lobes
        ang = math.pi / 5 + k * (2 * math.pi / 5) + math.pi
        for rr in range(2, int(r) - 2):
            x = int(round(cx + math.cos(ang) * rr))
            y = int(round(cy + math.sin(ang) * rr))
            if 0 <= x < S and 0 <= y < S:
                px[x, y] = DEEP
    px[int(cx) - 1, int(cy) - 1] = BRIGHT
    px[int(cx), int(cy) - 1] = BRIGHT
    dithered_shadow(im, cx + 4, cy + 4, r + 1, r - 2)
    save(im, "tree-2.png")


def gen_bush():
    """Small ground-hugging shrub, lighter greens, no shadow."""
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = im.load()
    cx, cy, r = 15.5, 17.5, 7.0
    for y in range(S):
        for x in range(S):
            d = math.hypot(x - cx, (y - cy) * 1.15) + random.uniform(-0.5, 0.5)
            if d > r + 0.5:
                continue
            if d > r - 0.9:
                px[x, y] = DEEP
            elif d > r * 0.5 and x + y > cx + cy:
                px[x, y] = MID
            else:
                px[x, y] = LIGHT
    clusters(im, cx, cy, r, 6, BRIGHT)
    clusters(im, cx, cy, r, 3, MID, towards=(1, 1))
    save(im, "bush-1.png")


def gen_tuft():
    """A few grass blades and flowers, decoration only (non-solid)."""
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = im.load()
    blades = [(-4, -2), (-1, 0), (2, -1), (4, 2), (0, 3)]
    for bx, by in blades:
        x0, y0 = 15 + bx, 18 + by
        lean = random.choice((-1, 0, 1))
        for i in range(random.randint(3, 5)):
            x = x0 + lean * (i // 2)
            y = y0 - i
            px[x, y] = BLADE
            if i == 0:
                px[x, y + 1] = MID
    for fx, fy, col in [(-3, -4, FLOWER_W), (3, -5, FLOWER_Y), (1, -1, FLOWER_W)]:
        x0, y0 = 15 + fx, 18 + fy
        px[x0, y0] = col
        px[x0 + 1, y0] = col
        px[x0, y0 + 1] = col
        px[x0 + 1, y0 + 1] = col
        px[x0 + (1 if col == FLOWER_W else 0), y0 + (1 if col == FLOWER_W else 0)] = FLOWER_Y
    save(im, "tuft-1.png")


if __name__ == "__main__":
    gen_tree1()
    gen_tree2()
    gen_bush()
    gen_tuft()
