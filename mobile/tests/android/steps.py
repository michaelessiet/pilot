"""Plays the scripts of steps of the iPhone's UI tests (../ui/PilotUITests.swift says what each is) on an Android
emulator: what is pressed by its name is found as TalkBack finds it (Screen.java), and touched for real. Of the
steps, those the keyboard of an iPhone has (`keyboard`, `caret`) and `pinch` aren't here."""
import base64
import pathlib
import re
import subprocess
import sys
import time

APP = "dev.uni.examples.pilot.phone"
START = f"{APP}/android.app.NativeActivity"
here = pathlib.Path(__file__).resolve().parent
# Pixels to a point: run.py sets the screen so.
SCALE = 2


def adb(*args, check=True):
    r = subprocess.run(["adb", *args], capture_output=True)
    if check and r.returncode != 0:
        sys.exit(f"adb {args}: {r.stdout.decode()}{r.stderr.decode()}")
    return r.stdout


def shell(words, check=True):
    return adb("shell", words, check=check).decode(errors="replace")


def picture(name):
    """Into the log as text (pictures.py reads it out again): made-up chats alone are on the screen."""
    png = adb("exec-out", "screencap", "-p")
    print(f"picture {name} {len(png)}")
    text = base64.b64encode(png).decode()
    for i in range(0, len(text), 4000):
        print(f"#{name}# {text[i:i + 4000]}")
    sys.stdout.flush()


class Screen:
    def __init__(self):
        adb("push", str(here / "screen.dex"), "/data/local/tmp/screen.dex")
        self.p = subprocess.Popen(["adb", "shell", "CLASSPATH=/data/local/tmp/screen.dex app_process / Screen 2>&1"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8")

    def ask(self, line):
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()
        out = []
        while True:
            got = self.p.stdout.readline()
            if not got:
                sys.exit(f"the reader of the screen is gone: {out}")
            got = got.rstrip("\r\n")
            if got == ".":
                return out
            out.append(got)

    def where(self, name, how="find"):
        got = self.ask(f"{how} {name}")
        if got and re.fullmatch(r"-?\d+ -?\d+ -?\d+ -?\d+", got[0]):
            return [int(x) for x in got[0].split()]
        return None

    def wait(self, name, seconds=15):
        end = time.time() + seconds
        while time.time() < end:
            if at := self.where(name):
                return at
            time.sleep(0.3)
        return None


def type_text(words):
    """Typed as by a keyboard of the emulator's own; Android's `input` takes a space as %s."""
    for i, line in enumerate(words.replace("\\n", "\n").split("\n")):
        if i:
            shell("input keyevent 66")
        if line:
            quoted = line.replace(" ", "%s").replace("'", "'\\''")
            shell(f"input text '{quoted}'")


def play(screen, script, name, tell=None):
    """Plays a script; whether every step went. `tell` hears what a step `tell` says."""
    print(f"\n== {name}")
    for raw in script.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        word, _, rest = line.partition(" ")
        print(f"STEP {line}", flush=True)
        n = [float(x) for x in re.findall(r"(?<!\S)-?\d+(?:\.\d+)?(?!\S)", rest)]
        bad = None
        if word == "tap":
            shell(f"input tap {int(n[0] * SCALE)} {int(n[1] * SCALE)}")
        elif word == "hold":
            shell(f"input swipe {int(n[0] * SCALE)} {int(n[1] * SCALE)} {int(n[0] * SCALE)} {int(n[1] * SCALE)} {int(n[2] * 1000)}")
        elif word == "drag":
            ms = int((n[4] if len(n) > 4 else 0.1) * 1000) + 100
            shell(f"input swipe {' '.join(str(int(v * SCALE)) for v in n[:4])} {ms}")
        elif word in ("type", "keys"):
            type_text(rest if word == "type" else rest.replace("_", " "))
        elif word == "key":
            k = rest.split()
            code = {"delete": 67, "return": 66}.get(k[0], 62)
            shell("input keyevent " + " ".join([str(code)] * (int(k[1]) if len(k) > 1 else 1)))
        elif word == "press":
            if not screen.wait(rest):
                bad = f"not there: {rest}"
            elif at := screen.where(rest, "come"):
                # What covers the whole screen, as the shade behind a sheet, is pressed near its top.
                tall = at[3] - at[1]
                shell(f"input tap {(at[0] + at[2]) // 2} {at[1] + int(tall * (0.06 if tall > 600 * SCALE else 0.5))}")
        elif word == "see":
            bad = None if screen.wait(rest) else f"not there: {rest}"
        elif word == "gone":
            end = time.time() + 15
            while screen.where(rest) and time.time() < end:
                time.sleep(0.3)
            bad = f"still there: {rest}" if screen.where(rest) else None
        elif word == "value":
            print("VALUE", screen.ask(f"value {rest or 'Message'}"))
        elif word == "clip":
            print(screen.ask(f"clip {rest}"))
        elif word == "tree":
            print("\n".join(screen.ask("tree")))
        elif word == "tell":
            tell(rest)
        elif word == "shot":
            picture(rest)
        elif word == "wait":
            time.sleep(n[0])
        elif word == "home":
            shell("input keyevent KEYCODE_HOME")
        elif word == "back":
            shell(f"am start -n {START}")
        elif word == "turn":
            shell(f"settings put system user_rotation {({'left': 1, 'right': 3}).get(rest, 0)}")
        else:
            bad = f"unknown step: {line}"
        if bad:
            print("WRONG", bad)
            print("\n".join(screen.ask("tree")))
            picture(f"{name}-wrong")
            return False
    return True
