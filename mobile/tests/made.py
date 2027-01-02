#!/usr/bin/env python3
"""Writes app/code/made.uni, the made-up team of the look around, from what Pilot Code says of its own.

    (cd .. && scripts/uni run tests/code_for_phone.uni) | python3 tests/made.py > app/code/made.uni
"""
import json
import sys

team = json.dumps(json.load(sys.stdin), ensure_ascii=False, separators=(",", ":"))
# The same words on a phone, which has no side to the right.
team = team.replace("You can answer each one here on the right.", "You can answer each one on the first page.")
for a, b in [("\\", "\\\\"), ('"', '\\"'), ("{", "\\{"), ("}", "\\}")]:
    team = team.replace(a, b)
print("// The made-up team that the app shows to somebody without a Mac (around.uni), as Pilot Code would send it: what")
print("// tests/code_for_phone.uni in Pilot's own folder prints of code/sample.uni. tests/made.py writes this file.")
print(f'pub const TEAM = "{team}"')
