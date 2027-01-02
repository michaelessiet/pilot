#!/usr/bin/env python3
"""The phone app on an Android emulator, by the scripts of steps: run.py APK STAND_IN. With made-up chats alone, and
in a folder that has wrangler (../code_check.mjs says how) with agents on written replies too."""
import pathlib
import subprocess
import sys
import tempfile
import time

from steps import APP, START, Screen, adb, here, play, shell


def log(since):
    return adb("logcat", "-d", "-T", since, "-v", "brief").decode(errors="replace")


def started(command, begins, **more):
    """A program of the computer's, and what comes after `begins` and a tab on one of its first lines."""
    out = tempfile.NamedTemporaryFile("w+", suffix=".log")
    p = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=out, stderr=out, text=True, bufsize=1, **more)
    for _ in range(600):
        for line in open(out.name):
            if line.startswith(begins + "\t"):
                return p, line.split("\t")[1].strip(), out
        time.sleep(0.3)
    sys.exit(f"{command[0]} said nothing of use: {open(out.name).read()}")


def main():
    apk, stand_in = sys.argv[1], sys.argv[2]
    shell("wm size 720x1560")
    shell("wm density 320")
    shell("settings put system screen_off_timeout 1800000")
    shell("settings put system accelerometer_rotation 0")
    shell("settings put secure show_ime_with_hard_keyboard 1")
    shell("locksettings set-pin 1234", check=False)
    time.sleep(3)
    adb("install", "-r", apk)
    since = shell("date '+%m-%d %H:%M:%S.000'").strip()
    print(shell(f"am start -W -n {START}"))
    screen = Screen()
    went = play(screen, (here / "../ui/steps/around.steps").read_text(), "around")

    # The made-up Pilot on the computer, which the emulator reaches as 10.0.2.2.
    pilot, link, out = started([stand_in, tempfile.mkdtemp(), "--port", "8811", "--at", "http://10.0.2.2:8811", "--line"], "code", cwd=here / "../../..")
    shell(f"am force-stop {APP}")
    shell(f"am start -W -n {START}")
    went = play(screen, (here / "chat.steps").read_text().replace("LINK", link), "chat") and went
    pilot.terminate()
    print("the made-up Pilot said:")
    print(open(out.name).read()[-3000:])

    if pathlib.Path("node_modules/.bin/wrangler").exists():
        # Pilot Code through the relay's own code, both on the computer: the emulator's localhost is led there.
        shell(f"pm clear {APP}")
        adb("reverse", "tcp:8797", "tcp:8797")
        code, link, out = started(["node", str(here / "../code_check.mjs"), "--hold"], "link")
        shell(f"am start -W -n {START}")
        went = play(screen, (here / "code.steps").read_text().replace("LINK", link), "code", tell=lambda w: (code.stdin.write(w + "\n"), code.stdin.flush())) and went
        code.terminate()
        print("Pilot Code's side said:")
        print(open(out.name).read()[-3000:])

    print("running:", shell(f"pidof {APP}", check=False).strip() or "no")
    print(shell(f"dumpsys meminfo {APP}", check=False))
    for line in log(since).splitlines():
        if any(w in line for w in ("Pilot Trial", "AndroidRuntime", "DEBUG", "uni ", "ActivityManager", "System.err")):
            print(line)
    print("ALL WENT" if went else "SOMETHING WENT WRONG")
    sys.exit(0 if went else 1)


main()
