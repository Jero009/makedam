#!/usr/bin/env python3
"""Generate remaining makedam assets (corners, grass, sand, rock, checkpoint
flag, sfx) derived from road-straight.png + audi-red-top-detail.png so the
palette stays identical to hand-drawn art. Deterministic: fixed seed.

Usage: python3 tools/gen_assets.py   (run from repo root)
Skips start/finish — that one is hand-made.
"""
import math
import os
import random
import struct
import wave

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
SFX = os.path.join(ASSETS, "sfx")
TILE = 32  # road tiles are 32x32 (2x2 of the 16px grid)
random.seed(11)  # grass/sand run first; later generators reseed themselves
# so their output stays byte-stable no matter which other generators change

# ---- palette (extracted from existing art) ----
GREEN_DARK = (75, 105, 47)
GREEN_LIGHT = (86, 105, 47)
GRAYS = [(110, 106, 106), (105, 106, 106), (97, 94, 94), (89, 86, 82), (84, 82, 82), (79, 77, 77)]
SAND_BASE = (150, 132, 94)
SAND_MID = (138, 120, 84)
SAND_DARK = (126, 108, 74)
ROCK_OUTLINE = (52, 50, 48)


def car_palette():
    im = Image.open(os.path.join(ASSETS, "audi-red-top-detail.png")).convert("RGBA")
    reds = {}
    for count, px in im.getcolors(maxcolors=10000):
        r, g, b, a = px
        if a > 0 and r > g + 30 and r > b + 30:
            reds[px[:3]] = reds.get(px[:3], 0) + count
    ordered = sorted(reds, key=lambda c: -reds[c])
    return ordered[0], ordered[-1]  # mid red, dark red


def speckled(base, alt, alt_chance, w=TILE, h=TILE):
    im = Image.new("RGB", (w, h), base)
    px = im.load()
    for y in range(h):
        for x in range(w):
            if random.random() < alt_chance:
                px[x, y] = alt
    return im


def save(im, name):
    path = os.path.join(ASSETS, name)
    im.save(path)
    print("wrote", os.path.relpath(path, ROOT))


# ---- grass / sand tiles ----
def gen_grass():
    save(speckled(GREEN_DARK, GREEN_LIGHT, 0.12), "grass-1.png")
    im2 = speckled(GREEN_DARK, GREEN_LIGHT, 0.10)
    px = im2.load()
    for _ in range(14):  # a few tiny grass tufts
        x, y = random.randrange(2, TILE - 2), random.randrange(2, TILE - 2)
        px[x, y] = GREEN_LIGHT
        px[x + 1, y] = GREEN_DARK
        px[x, y + 1] = GREEN_LIGHT
    save(im2, "grass-2.png")


def gen_sand():
    im = Image.new("RGB", (TILE, TILE), SAND_BASE)
    px = im.load()
    for y in range(TILE):
        for x in range(TILE):
            r = random.random()
            if r < 0.10:
                px[x, y] = SAND_MID
            elif r < 0.14:
                px[x, y] = SAND_DARK
    save(im, "sand.png")


# ---- road corners: 45-degree diagonal makadam band ----
def gen_corners():
    random.seed(12)
    vroad = Image.open(os.path.join(ASSETS, "road-straight.png")).convert("RGB")
    hroad = vroad.transpose(Image.ROTATE_90)
    vp, hp = vroad.load(), hroad.load()

    def grass_speckle():
        return random.choice([GREEN_DARK, GREEN_DARK, GREEN_DARK, GREEN_LIGHT])

    # elbow connecting WEST + SOUTH edges: diagonal band from west-center to south-center,
    # grass in the outer (NE) corner and thin slivers in NW/SE.
    corner = Image.new("RGB", (TILE, TILE))
    px = corner.load()
    HW = 14.0  # band half-width -> ~28px road, matching the full-width straights
    for y in range(TILE):
        for x in range(TILE):
            d = abs(y - (x + 16)) + random.uniform(-1.0, 1.0)
            # the inner quadrant of the bend gains makadam out to the tile
            # corner, so the band meets the wedge fill without a grass wedge
            inner = x < TILE // 2 and y > TILE // 2
            hw = HW + 5 if inner else HW
            if d <= hw:
                # inside the band: makadam in the orientation of the nearer
                # connected straight, so corners read like straights
                px[x, y] = hp[x, y] if x < TILE - y else vp[x, y]
            elif d <= hw + 3.5:
                # blend edge: grass bleeding into the band
                px[x, y] = grass_speckle() if random.random() < 0.5 \
                        else (hp[x, y] if x < TILE - y else vp[x, y])
            else:
                px[x, y] = grass_speckle() if random.random() < 0.12 else GREEN_DARK

    variants = {
        "road-corner-es.png": corner.transpose(Image.FLIP_LEFT_RIGHT),   # East + South
        "road-corner-wn.png": corner.transpose(Image.FLIP_TOP_BOTTOM),   # West + North
        "road-corner-en.png": corner.transpose(Image.ROTATE_180),        # East + North
    }
    save(corner, "road-corner-ws.png")
    for name, im in variants.items():
        save(im, name)


# ---- rock (obstacle) ----
def gen_rock():
    random.seed(13)
    w, h = 24, 20
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = im.load()
    cx, cy = w / 2, h / 2
    for y in range(h):
        for x in range(w):
            dx, dy = x - cx, (y - cy) * 1.25
            d = math.hypot(dx, dy) + random.random() * 1.2
            if d < 9.5:
                shade = random.choice(GRAYS[:5]) if d > 6.5 or x < cx else random.choice(GRAYS[:2])
                px[x, y] = shade + (255,)
    # outline pass
    solid = {(x, y) for y in range(h) for x in range(w) if px[x, y][3] > 0}
    for (x, y) in list(solid):
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if (nx, ny) not in solid and 0 <= nx < w and 0 <= ny < h:
                px[nx, ny] = ROCK_OUTLINE + (255,)
    save(im, "rock.png")


# ---- checkpoint flag ----
def gen_checkpoint():
    random.seed(14)
    mid, dark = car_palette()
    w, h = 16, 24
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = im.load()
    pole_x = 4
    for y in range(2, h):  # pole
        px[pole_x, y] = GRAYS[5] + (255,)
        px[pole_x + 1, y] = GRAYS[1] + (255,)
    px[pole_x, 1] = GRAYS[1] + (255,)  # pole cap
    for fy in range(3, 11):  # flag
        for fx in range(pole_x + 2, pole_x + 12):
            edge = fy in (3, 10) or fx == pole_x + 11
            px[fx, fy] = (dark if edge else mid) + (255,)
    save(im, "checkpoint.png")


# ---- sfx ----
def write_wav(name, samples, rate=22050):
    path = os.path.join(SFX, name)
    os.makedirs(SFX, exist_ok=True)
    with wave.open(path, "w") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(rate)
        frames = b"".join(struct.pack("<h", max(-32767, min(32767, int(s * 32767)))) for s in samples)
        f.writeframes(frames)
    print("wrote", os.path.relpath(path, ROOT), f"{len(samples)/rate:.2f}s")


def gen_sfx():
    random.seed(15)
    rate = 22050

    # engine loop: 1.0s, integer-cycle partials so the loop is seamless
    n = rate
    eng = []
    for i in range(n):
        t = i / rate
        vib = 1.0 + 0.03 * math.sin(2 * math.pi * 2 * t)
        v = 0.5 * math.sin(2 * math.pi * 88 * vib * t)
        v += 0.3 * math.sin(2 * math.pi * 132 * t)
        v += 0.15 * math.sin(2 * math.pi * 176 * t)
        v += 0.05 * (random.random() * 2 - 1)
        eng.append(v * 0.6)
    write_wav("engine.wav", eng)

    # checkpoint ping
    n = int(0.18 * rate)
    ping = [0.8 * math.exp(-i / (rate * 0.04)) * math.sin(2 * math.pi * 1318 * i / rate) for i in range(n)]
    write_wav("checkpoint.wav", ping)

    # lap done: little arpeggio
    notes = [(523, 0.0), (659, 0.12), (784, 0.24), (1047, 0.36)]
    n = int(0.6 * rate)
    lap = [0.0] * n
    for freq, start in notes:
        s0 = int(start * rate)
        for i in range(s0, min(n, s0 + int(0.22 * rate))):
            lap[i] += 0.5 * math.exp(-(i - s0) / (rate * 0.07)) * math.sin(2 * math.pi * freq * (i - s0) / rate)
    write_wav("lap_done.wav", lap)

    # crash: noise burst + low thump
    n = int(0.35 * rate)
    crash = []
    for i in range(n):
        env = math.exp(-i / (rate * 0.08))
        v = 0.6 * env * (random.random() * 2 - 1)
        v += 0.5 * env * math.sin(2 * math.pi * 70 * i / rate)
        crash.append(v)
    write_wav("crash.wav", crash)




def gen_fills():
    """Wedge fill tiles: makadam that continues the adjacent band's grain
    into the inner wedge. Per-side treatment (state digit in the file name,
    order N,E,S,W): 0 = road tile or another fill (plain, seamless), 2 =
    grass/forest (strong grass fade). Grain follows the road neighbours:
    horizontal when the band above/below connects, vertical otherwise."""
    random.seed(23)  # keep the other generators' sequences untouched

    vroad = Image.open(os.path.join(ASSETS, "road-straight.png")).convert("RGB")
    hroad = vroad.transpose(Image.ROTATE_90)
    hr, vr = hroad.load(), vroad.load()
    # clean band columns/rows only: skip the baked grass edges and the
    # dirt patch, so fills match the band tone exactly
    clean = list(range(2, 13)) + list(range(20, 30))
    # the band's occasional dark and light flecks
    specks = [(79, 77, 77), (110, 106, 106)]

    def grass_px():
        return random.choice([GREEN_DARK, GREEN_DARK, GREEN_DARK, GREEN_LIGHT])

    fade_p = [1.0, 0.7, 0.45, 0.2, 0.05]

    def fade(px, side):
        # per-row/column wobble so the boundary meanders organically
        wobble = [random.randint(-1, 2) for _ in range(TILE)]
        for t in range(5):
            for o in range(TILE):
                i = min(4, max(0, t + wobble[o]))
                if random.random() < fade_p[i]:
                    if side == 0:
                        px[o, t] = grass_px()
                    elif side == 1:
                        px[TILE - 1 - t, o] = grass_px()
                    elif side == 2:
                        px[o, TILE - 1 - t] = grass_px()
                    else:
                        px[t, o] = grass_px()

    for n in (0, 2):
        for e in (0, 2):
            for s in (0, 2):
                for w in (0, 2):
                    im = Image.new("RGB", (TILE, TILE))
                    px = im.load()
                    # continue the streaks of a horizontal band (rows mixed
                    # with their neighbours so no hard stripe forms) or a
                    # vertical band (same columns), plus rare band flecks
                    horiz = n == 0 or s == 0
                    vert = e == 0 or w == 0
                    for y in range(TILE):
                        for x in range(TILE):
                            if horiz or not vert:
                                yy = min(TILE - 1, max(0, y + random.choice([-1, 0, 0, 0, 1])))
                                px[x, y] = hr[random.choice(clean), yy]
                            else:
                                xx = min(TILE - 1, max(0, x + random.choice([-1, 0, 0, 0, 1])))
                                px[x, y] = vr[xx, random.choice(clean)]
                    for y in range(TILE):
                        for x in range(TILE):
                            if random.random() < 0.05:
                                px[x, y] = random.choice(specks)
                    states = {0: n, 1: e, 2: s, 3: w}
                    for side in range(4):
                        if states[side] == 2:
                            fade(px, side)
                    save(im, "fill-%d%d%d%d.png" % (n, e, s, w))


def gen_forest():
    """Border canopy tiles: dense treetops with a dithered grass fade on
    the sides facing the map interior (fade digits, order N,E,S,W)."""
    random.seed(31)
    base = [(40, 58, 26), (46, 66, 30)]
    rim = (34, 48, 22)
    crown = [(52, 74, 34), (58, 84, 38), (66, 94, 40)]
    grass = [(75, 105, 47), (75, 105, 47), (86, 105, 47)]
    fade_p = [0.85, 0.55, 0.3, 0.12, 0.04]

    for n in (0, 1):
        for e in (0, 1):
            for s in (0, 1):
                for w in (0, 1):
                    im = Image.new("RGB", (TILE, TILE))
                    px = im.load()
                    for y in range(TILE):
                        for x in range(TILE):
                            px[x, y] = random.choice(base)
                    # crowns pulled away from the faded (interior) sides
                    x0 = 12 if w else 3
                    x1 = TILE - (12 if e else 3)
                    y0 = 12 if n else 3
                    y1 = TILE - (12 if s else 3)
                    spots = [(x0 + 2, y0 + 2), (x1 - 3, y0 + 2),
                             (x0 + 2, y1 - 3), (x1 - 3, y1 - 3)]
                    random.shuffle(spots)
                    for bx, by in spots:
                        r = 8 + random.randint(0, 2)
                        for y in range(TILE):
                            for x in range(TILE):
                                d = math.hypot(x - bx, y - by) + random.uniform(-0.8, 0.8)
                                if d > r:
                                    continue
                                if d > r - 1.2:
                                    px[x, y] = rim
                                else:
                                    t = ((x - bx) + (y - by)) / (2.0 * r)
                                    px[x, y] = random.choice(crown) if t < 0.3 else \
                                            (crown[0] if t < 0.6 else base[1])
                    # dithered grass fade toward the interior sides
                    fades = {0: n, 1: e, 2: s, 3: w}
                    for side in range(4):
                        if not fades[side]:
                            continue
                        for t in range(5):
                            for o in range(TILE):
                                if random.random() < fade_p[t]:
                                    if side == 0:
                                        px[o, t] = random.choice(grass)
                                    elif side == 1:
                                        px[TILE - 1 - t, o] = random.choice(grass)
                                    elif side == 2:
                                        px[o, TILE - 1 - t] = random.choice(grass)
                                    else:
                                        px[t, o] = random.choice(grass)
                    save(im, "forest-%d%d%d%d.png" % (n, e, s, w))


def gen_horizontal_road():
    im = Image.open(os.path.join(ASSETS, "road-straight.png")).convert("RGB")
    save(im.transpose(Image.ROTATE_90), "road-straight-h.png")


if __name__ == "__main__":
    gen_grass()
    gen_sand()
    gen_corners()
    gen_rock()
    gen_checkpoint()
    gen_sfx()
    gen_horizontal_road()
    gen_fills()
    gen_forest()
    print("done — start/finish generated by tools/gen_gates.py")
