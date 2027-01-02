#!/usr/bin/env python3
"""Reads the pictures out of a log of run.py: pictures.py LOG FOLDER"""
import base64
import collections
import pathlib
import re
import sys

parts = collections.OrderedDict()
for line in open(sys.argv[1], errors="replace"):
    m = re.search(r"#([\w-]+)# ([A-Za-z0-9+/=]+)\s*$", line)
    if m:
        parts.setdefault(m[1], []).append(m[2])
for name, text in parts.items():
    to = pathlib.Path(sys.argv[2]) / f"{name}.png"
    to.write_bytes(base64.b64decode("".join(text)))
    print(to)
