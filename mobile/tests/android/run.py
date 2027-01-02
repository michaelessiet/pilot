#!/usr/bin/env python3
"""The phone app on an Android emulator: what its pages look like, and what it says. Pictures go into the log as
text (pictures.py reads them out again), since they hold made-up chats alone."""
import base64
import subprocess
import sys
import time

APP = "dev.uni.examples.pilot.phone"
START = f"{APP}/android.app.NativeActivity"


def adb(*args, check=True):
    r = subprocess.run(["adb", *args], capture_output=True)
    if check and r.returncode != 0:
        sys.exit(f"adb {args}: {r.stdout.decode()}{r.stderr.decode()}")
    return r.stdout


def shell(words, check=True):
    return adb("shell", words, check=check).decode(errors="replace")


def picture(name):
    png = adb("exec-out", "screencap", "-p")
    print(f"picture {name} {len(png)}")
    text = base64.b64encode(png).decode()
    for i in range(0, len(text), 4000):
        print(f"#{name}# {text[i:i + 4000]}")
    sys.stdout.flush()


def tap(x, y):
    """In the pictures' own points, of which there are 360 across."""
    shell(f"input tap {int(x * 2)} {int(y * 2)}")


def log(since):
    return adb("logcat", "-d", "-T", since, "-v", "brief").decode(errors="replace")


def main():
    apk = sys.argv[1]
    shell("wm size 720x1560")
    shell("wm density 320")
    shell("settings put system screen_off_timeout 1800000")
    shell("settings put secure show_ime_with_hard_keyboard 1")
    time.sleep(3)
    adb("install", "-r", apk)
    since = shell("date '+%m-%d %H:%M:%S.000'").strip()
    print(shell(f"am start -W -n {START}"))
    time.sleep(4)
    picture("first")
    tap(180, 690)
    time.sleep(3)
    picture("around")
    print("running:", shell(f"pidof {APP}", check=False).strip() or "no")
    said = log(since)
    for line in said.splitlines():
        if "Pilot Trial" in line or "AndroidRuntime" in line or "DEBUG" in line or "uni " in line or "ActivityManager" in line:
            print(line)


main()
