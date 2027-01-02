"""Takes one picture out of tests/phone_screen.bin, and draws what a camera would see of a code on a Mac:
what tests/pages.uni shows where a phone would have the Mac's screen and the camera. Needs ffmpeg and Pillow.

    python3 mobile/tests/picture.py DIR
"""
import os
import struct
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
b = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../tests/phone_screen.bin"), "rb").read()
at, stream, shown = 0, b"", 0
while at < len(b) and shown < 61:
    n, kind = struct.unpack_from(">qq", b, at)
    d = b[at + 48:at + 48 + n]
    at += 48 + n
    if kind == 2:
        k, p = 6, b""
        for count in (d[5] & 31, None):
            if count is None:
                count, k = d[k], k + 1
            for _ in range(count):
                m = struct.unpack_from(">H", d, k)[0]
                p += b"\0\0\0\1" + d[k + 2:k + 2 + m]
                k += 2 + m
        stream += p
        continue
    k = 0
    while k < n:
        m = struct.unpack_from(">I", d, k)[0]
        stream += b"\0\0\0\1" + d[k + 4:k + 4 + m]
        k += 4 + m
    shown += 1
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "h264", "-i", "-", "-vf", "select=eq(n\\,40)", "-frames:v", "1", f"{out}/screen.png"], input=stream, check=True)

# A code that says nothing: a pattern of squares, out of focus a little, on a Mac's settings page.
img = Image.new("RGB", (900, 1950), (52, 50, 49))
d = ImageDraw.Draw(img)
d.rounded_rectangle((60, 560, 1100, 1460), 30, fill=(246, 245, 243))
x = 12345
for r in range(29):
    for c in range(29):
        x = (x * 1103515245 + 12345) & 0x7FFFFFFF
        corner = any(a <= r < a + 7 and e <= c < e + 7 for a, e in ((0, 0), (0, 22), (22, 0)))
        ring = any((r - a in (0, 6) and 0 <= c - e <= 6) or (c - e in (0, 6) and 0 <= r - a <= 6) or (2 <= r - a <= 4 and 2 <= c - e <= 4) for a, e in ((0, 0), (0, 22), (22, 0)))
        if ring or (not corner and x >> 16 & 1):
            d.rectangle((246 + c * 14, 770 + r * 14, 260 + c * 14, 784 + r * 14), fill=(30, 29, 28))
img.filter(ImageFilter.GaussianBlur(1.5)).save(f"{out}/camera.png")
