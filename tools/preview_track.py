#!/usr/bin/env python3
"""Render the track as main.gd builds it, without running Godot.

Parses LOOP_CORNERS / DECOR / SAND_CELLS / CORNER_OUTER out of
scripts/main.gd and composites the real asset PNGs with the same tile
picking, haybale, decor and checkpoint placement rules. Also sanity-checks
the loop (every road cell needs exactly 2 track neighbours, decor must sit
on grass). Usage:

    python3 tools/preview_track.py [out.png]
"""
import ast
import math
import os
import re
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
TILE = 32
GRID_W, GRID_H = 26, 20
RESAMPLE = Image.Resampling.NEAREST


def gd_const(name):
    """Extract a GDScript const literal as Python data."""
    src = open(os.path.join(ROOT, "scripts", "main.gd")).read()
    m = re.search(r"^const %s(?::[^=]+)?\s*[:=]=?\s" % name, src, re.M)
    start = m.end()
    depth = 0
    lit = ""
    for i in range(start, len(src)):
        if src[i] in "([{":
            depth += 1
        elif src[i] in ")]}":
            depth -= 1
            if depth == 0:
                lit = src[start:i + 1]
                break
    lit = re.sub(r"Vector2[i]?\(", "(", lit)
    return ast.literal_eval(lit)


def build_loop(corners):
    cells = []
    for i in range(len(corners) - 1):
        a, b = corners[i], corners[i + 1]
        step = ((b[0] > a[0]) - (b[0] < a[0]), (b[1] > a[1]) - (b[1] < a[1]))
        c = a
        while c != b:
            if c not in cells:
                cells.append(c)
            c = (c[0] + step[0], c[1] + step[1])
    if cells[-1] != cells[0]:
        cells.append(cells[0])
    return cells


def tile_name(cell, cs):
    n = (cell[0], cell[1] - 1) in cs
    s = (cell[0], cell[1] + 1) in cs
    e = (cell[0] + 1, cell[1]) in cs
    w = (cell[0] - 1, cell[1]) in cs
    deg = n + s + e + w
    if deg != 2:
        print("WARN: cell %s has %d track neighbours (tile picking assumes 2)" % (cell, deg))
    if n and s:
        return "road-straight"
    if e and w:
        return "road-straight-h"
    if w and s:
        return "road-corner-ws"
    if e and s:
        return "road-corner-es"
    if w and n:
        return "road-corner-wn"
    if e and n:
        return "road-corner-en"
    print("WARN: cell %s has no neighbour pair" % (cell,))
    return "road-straight"


def sprite(name):
    return Image.open(os.path.join(ASSETS, name)).convert("RGBA")


def paste_center(out, im, cx, cy):
    out.paste(im, (int(cx - im.width / 2), int(cy - im.height / 2)), im)


def main():
    corners = gd_const("LOOP_CORNERS")
    decor = gd_const("DECOR")
    sand = set(gd_const("SAND_CELLS"))
    hay_arc = gd_const("HAY_ARC")
    corner_inner = gd_const("CORNER_INNER")
    n_cp = gd_const("N_CHECKPOINTS")
    cells = build_loop(corners)
    cs = set(cells[:-1])

    out = Image.new("RGB", (GRID_W * TILE, GRID_H * TILE))
    for y in range(GRID_H):
        for x in range(GRID_W):
            name = "sand" if (x, y) in sand else ("grass-2" if (x * 928371 + y * 123457) % 100 < 14 else "grass-1")
            if x <= 0 or y <= 0 or x >= 25 or y >= 19:
                name = "forest-%d%d%d%d.png" % (int(y >= 19), int(x >= 25), int(y <= 0), int(x <= 0))
                out.paste(sprite(name), (x * TILE, y * TILE))
                continue
            out.paste(sprite(name + ".png"), (x * TILE, y * TILE))
    for cell in cells:
        out.paste(sprite(tile_name(cell, cs) + ".png"), (cell[0] * TILE, cell[1] * TILE))
    # apex fill: widen every corner into its inner wedge, fill tile chosen
    # from the finished road set exactly like main.gd (grass-side strips)
    apex_claims = {}
    for cell in cells[:-1]:
        name = tile_name(cell, cs)
        if name in corner_inner:
            dx, dy = corner_inner[name]
            apex = (cell[0] + dx, cell[1] + dy)
            apex_claims.setdefault(apex, True)
    road_all = cs | set(apex_claims)
    for apex in apex_claims:
        n = 0 if (apex[0], apex[1] - 1) in road_all else 2
        e = 0 if (apex[0] + 1, apex[1]) in road_all else 2
        s = 0 if (apex[0], apex[1] + 1) in road_all else 2
        w = 0 if (apex[0] - 1, apex[1]) in road_all else 2
        out.paste(sprite("fill-%d%d%d%d.png" % (n, e, s, w)), (apex[0] * TILE, apex[1] * TILE))
    out.paste(sprite("finish-tile.png"), (cells[0][0] * TILE, cells[0][1] * TILE))
    out.paste(sprite("start-title.png"), (cells[3][0] * TILE, cells[3][1] * TILE))

    # haybale arcs around every bend, jittered like _place_turn_hay
    hay = sprite("haybale-1.png")
    hay_count = 0
    for cell in cells[:-1]:
        name = tile_name(cell, cs)
        if name in hay_arc:
            arc = hay_arc[name]
            ix, iy = arc["inner"]
            cx = cell[0] * TILE + ix
            cy = cell[1] * TILE + iy
            a0, a1 = arc["a0"], arc["a1"]
            for k in range(3):
                t = 0.12 + 0.76 * (k / 2.0)
                ang = math.radians(a0 + (a1 - a0) * t)
                h = int(abs(cell[0] * 73856093 + cell[1] * 19349663 + k * 83492791)) % 49
                jx = h % 7 - 3
                jy = h // 7 % 7 - 3
                paste_center(out, hay, cx + math.cos(ang) * 26 + jx, cy + math.sin(ang) * 26 + jy)
                hay_count += 1
    print("haybales on turns:", hay_count)

    # decor, same order/alternation as _spawn_decor (trees alternate via i % 3)
    tex_for = {"tree": "tree-1.png", "tree2": "tree-2.png", "bush": "bush-1.png",
               "tuft": "tuft-1.png", "rock": "rock.png",
               "hay": "haybale-1.png", "hay2": "hay-shquere-1.png"}
    i = 0
    for kind in decor:
        for cell in decor[kind]:
            if cell in cs:
                print("WARN: decor %s %s sits on the road" % (kind, cell))
            if cell in sand:
                print("WARN: decor %s %s sits on sand" % (kind, cell))
            tex = tex_for["tree2" if (kind == "tree" and i % 3 == 1) else kind]
            paste_center(out, sprite(tex), cell[0] * TILE + TILE / 2, cell[1] * TILE + TILE / 2)
            i += 1

    # checkpoint flags (skip index 0), center offset (0, -12) as in main.gd
    step = len(cells) // n_cp
    flag = sprite("checkpoint.png")
    for k in range(n_cp):
        if k == 0:
            continue
        cell = cells[k * step]
        paste_center(out, flag, cell[0] * TILE + TILE / 2, cell[1] * TILE + TILE / 2 - 12)

    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "track-preview.png")
    out = out.resize((out.width * 2, out.height * 2), RESAMPLE)
    out.save(path)
    print("wrote", path, "| track cells:", len(cells) - 1)


if __name__ == "__main__":
    main()
