"""Draws the made-up Mac screen that tests/phone_stand_in.uni shows a phone, and writes it as
tests/phone_screen.bin: the pieces of H.264 video that Pilot's own encoder gives (pilot/view.uni),
each after its length, kind, number, time, width and height. Needs ffmpeg and Pillow.

    python3 tests/phone_screen.py

Six seconds at 60 pictures a second, which go round without a jump. A window moves evenly, so that an
uneven one shows at once, and every picture has its number, so that a film of the phone shows which
were left out.
"""
import math
import os
import struct
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

W, H, FPS, N = 1920, 1200, 60, 360
HERE = os.path.dirname(os.path.abspath(__file__))


def font(size):
    for path in ("/usr/share/fonts/opentype/inter/Inter-Medium.otf", "/System/Library/Fonts/Helvetica.ttc"):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default(size)


def window(d, x, y, w, h, title, fill=(253, 252, 250)):
    d.rounded_rectangle((x + 4, y + 10, x + w + 4, y + h + 10), 20, fill=(28, 34, 46))
    d.rounded_rectangle((x, y, x + w, y + h), 20, fill=fill)
    for k, c in enumerate(((255, 95, 87), (254, 188, 46), (40, 200, 64))):
        d.ellipse((x + 22 + k * 30, y + 20, x + 40 + k * 30, y + 38), fill=c)
    d.text((x + w / 2, y + 29), title, font=font(22), fill=(70, 66, 62), anchor="mm")


def still():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    for y in range(H):
        k = y / H
        d.line((0, y, W, y), fill=(int(44 + 52 * k), int(62 + 30 * k), int(92 - 20 * k)))
    d.rectangle((0, 0, W, 40), fill=(36, 42, 58))
    d.text((28, 20), "Notes   File   Edit   View   Window", font=font(20), fill=(235, 235, 240), anchor="lm")
    d.text((W - 28, 20), "Fri 10:42", font=font(20), fill=(235, 235, 240), anchor="rm")
    window(d, 90, 110, 1120, 900, "Trip to Porto")
    lines = ["Trip to Porto", "", "Train at 9:12, back on Sunday at 18:40", "Hotel by the river, two nights", "", "To do", "   Ask Ana about dinner on Friday", "   Print the tickets", "   Water the plants"]
    for k, line in enumerate(lines):
        d.text((150, 220 + k * 62), line, font=font(44 if k in (0, 5) else 30), fill=(40, 37, 34), anchor="lm")
    return img


def pictures(out):
    back = still()
    big, small = font(64), font(24)
    for n in range(N):
        img = back.copy()
        d = ImageDraw.Draw(img)
        t = 2 * math.pi * n / N
        x, y = 1120 + 300 * math.sin(t), 560 + 220 * math.sin(2 * t)
        window(d, x - 260, y - 180, 520, 360, "Timer")
        d.text((x, y + 6), f"{n:03d}", font=big, fill=(191, 86, 54), anchor="mm")
        d.text((x, y + 80), f"{n / FPS:.2f} s", font=small, fill=(104, 101, 98), anchor="mm")
        a = 2 * math.pi * (n % FPS) / FPS
        d.line((x + 190, y + 110, x + 190 + 36 * math.sin(a), y + 110 - 36 * math.cos(a)), fill=(191, 86, 54), width=6)
        out.write(img.tobytes())
    out.close()


def units(stream):
    """The parts of an H.264 stream, without the marks between them."""
    at = stream.find(b"\0\0\1")
    while at >= 0:
        end = stream.find(b"\0\0\1", at + 3)
        part = stream[at + 3 : end if end >= 0 else len(stream)]
        yield part.rstrip(b"\0") if end >= 0 else part
        at = end


def main():
    how = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-"]
    how += ["-c:v", "libx264", "-profile:v", "high", "-preset", "slow", "-crf", "27", "-bf", "0", "-refs", "1", "-g", str(FPS), "-sc_threshold", "0", "-pix_fmt", "yuv420p"]
    how += ["-x264-params", "slices=1:aud=0:repeat-headers=1", "-f", "h264", "-"]
    p = subprocess.Popen(how, stdin=subprocess.PIPE, stdout=open("/tmp/phone_screen.h264", "wb"))
    pictures(p.stdin)
    if p.wait():
        sys.exit("ffmpeg failed")
    sps = pps = b""
    out, n = [], 0
    with open("/tmp/phone_screen.h264", "rb") as f:
        stream = f.read()
    for u in units(stream):
        kind = u[0] & 31
        if kind == 7:
            sps = u
        elif kind == 8:
            pps = u
        elif kind in (1, 5):
            at = n * 1000 // FPS
            if kind == 5:
                setup = b"\1" + sps[1:4] + b"\xff\xe1" + struct.pack(">H", len(sps)) + sps + b"\1" + struct.pack(">H", len(pps)) + pps
                out.append((2, at, setup))
            out.append((1 if kind == 5 else 0, at, struct.pack(">I", len(u)) + u))
            n += 1
    assert n == N, n
    with open(os.path.join(HERE, "phone_screen.bin"), "wb") as f:
        for k, (kind, at, data) in enumerate(out):
            f.write(struct.pack(">6Q", len(data), kind, k + 1, at, W, H) + data)


main()
