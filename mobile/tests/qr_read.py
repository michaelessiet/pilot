#!/usr/bin/env python3
"""How well app/qr_read.uni reads codes as a phone's camera sees them on a screen: turned, leaning, soft, grainy,
lit from a side, near and far. Needs Pillow. `UNI=… python3 tests/qr_read.py [HOW MANY]`"""
import os
import pathlib
import random
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFilter

here = pathlib.Path(__file__).resolve().parent.parent
uni = os.environ.get("UNI", str(here / "uni"))
many = int(sys.argv[1]) if len(sys.argv) > 1 else 40
random.seed(7)
tmp = pathlib.Path(tempfile.mkdtemp())
subprocess.run([uni, "build", "--release", "tests/qr_read.uni", "-o", str(tmp / "read")], cwd=here, check=True, capture_output=True)


def code(text):
    lines = subprocess.run([tmp / "read", "draw", text], check=True, capture_output=True, text=True).stdout.split()
    n = len(lines)
    im = Image.new("L", ((n + 8) * 12,) * 2, 255)
    d = ImageDraw.Draw(im)
    for y, line in enumerate(lines):
        for x, c in enumerate(line):
            if c == "#":
                d.rectangle([(x + 4) * 12, (y + 4) * 12, (x + 4) * 12 + 11, (y + 4) * 12 + 11], fill=0)
    return im, n


def coefficients(to, source):
    """Of the map that takes the picture's places `to` to the code's `source`, for Image.transform."""
    rows = []
    for (x, y), (u, v) in zip(to, source):
        rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y, u])
        rows.append([0, 0, 0, x, y, 1, -v * x, -v * y, v])
    for c in range(8):
        p = max(range(c, 8), key=lambda r: abs(rows[r][c]))
        rows[c], rows[p] = rows[p], rows[c]
        for r in range(8):
            if r != c:
                f = rows[r][c] / rows[c][c]
                rows[r] = [a - f * b for a, b in zip(rows[r], rows[c])]
    return [rows[r][8] / rows[r][r] for r in range(8)]


def seen(im, size, lean, turn, soft, grain, side, upside):
    """The code in a 960 by 720 picture, `size` points across."""
    import math
    w, h = 960, 720
    n = im.width
    half = size / 2
    corners = [(-half, -half), (half, -half), (half, half), (-half, half)]
    out = []
    ax, ay = random.uniform(-lean, lean), random.uniform(-lean, lean)
    for x, y in corners:
        a = math.radians(turn)
        x, y = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)
        z = 1 + (x * math.sin(math.radians(ax)) + y * math.sin(math.radians(ay))) / (size * 2.2)
        out.append((w / 2 + x * math.cos(math.radians(ax)) / z, h / 2 + y * math.cos(math.radians(ay)) / z))
    back = Image.new("L", (w, h), random.choice([30, 90, 200]))
    k = coefficients(out, [(0, 0), (n, 0), (n, n), (0, n)])
    big = im.transform((w, h), Image.Transform.PERSPECTIVE, k, Image.Resampling.BICUBIC, fillcolor=0)
    cover = Image.new("L", im.size, 255).transform((w, h), Image.Transform.PERSPECTIVE, k, fillcolor=0)
    back.paste(big, (0, 0), cover)
    back = back.filter(ImageFilter.GaussianBlur(soft))
    light = Image.linear_gradient("L").resize((w, h)).rotate(random.choice([0, 90, 180]), expand=False)
    px, lx = back.load(), light.load()
    for y in range(h):
        for x in range(w):
            v = px[x, y] * (1 - side * lx[x, y] / 255) * 0.8 + 25 + random.gauss(0, grain)
            px[x, y] = max(0, min(255, int(v)))
    return back


link = "https://pilot-tunnel.example.workers.dev/m/" + "a1" * 12 + "#pair=" + "Ab3_" * 16 + "&key=" + "Zx9-" * 10
texts = [link, "https://mac.example.ts.net/#pair=abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQ", "http://192.168.1.20:8799/#pair=" + "q" * 300]
right = {}
slow = []
for what, text in enumerate(texts):
    im, n = code(text)
    paths = []
    kinds = []
    for k in range(many):
        module = random.uniform(2.6, 620 / (n + 8))
        how = dict(size=module * (n + 8), lean=random.uniform(0, 35), turn=random.choice([0, 0, 0, 90, 180, 270]) + random.uniform(-25, 25), soft=random.uniform(0, module * 0.35), grain=random.uniform(0, 12), side=random.uniform(0, 0.6), upside=False)
        p = tmp / f"{what}-{k}.pgm"
        seen(im, **how).save(p)
        paths.append(str(p))
        kinds.append(how)
    lines = subprocess.run([tmp / "read", *paths], check=True, capture_output=True, text=True).stdout.splitlines()
    ok = 0
    for line, how, p in zip(lines, kinds, paths):
        ms, got = line.split("\t", 1)
        slow.append(int(ms))
        if got == text:
            ok += 1
        else:
            print("not read" if got == "-" else "WRONG", p, {a: round(b, 1) for a, b in how.items()}, "module", round(how["size"] / (n + 8), 1))
    print(f"{n} modules: {ok} of {many}")
empty = tmp / "none.pgm"
Image.effect_noise((960, 720), 90).save(empty)
print("noise:", subprocess.run([tmp / "read", str(empty)], check=True, capture_output=True, text=True).stdout.strip())
slow.sort()
print(f"took {slow[len(slow) // 2]} ms, at most {slow[-1]}")
