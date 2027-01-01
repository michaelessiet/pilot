#!/bin/sh
# How soon the app finds a made-up Pilot again that went away (gap.uni). About a minute, apart from check.sh for
# that. UNI names another compiler than the pinned one.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
uni=${UNI:-"$here/uni"}
tmp=$(mktemp -d)
trap '[ ! -f "$tmp/mac.pid" ] || kill -CONT $(cat "$tmp/mac.pid") 2>/dev/null || true; [ ! -f "$tmp/mac.pid" ] || kill $(cat "$tmp/mac.pid") 2>/dev/null || true; rm -rf "$tmp"' EXIT
(cd "$here/.." && "$uni" build tests/phone_stand_in.uni -o "$tmp/stand-in") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
(cd "$here" && "$uni" build tests/gap.uni -o "$tmp/gap") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
cd "$here/.."
"$tmp/stand-in" "$tmp/mac" --port 8821 --line > "$tmp/mac.log" 2>&1 &
echo $! > "$tmp/mac.pid"
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    code=$(sed -n 's/^code	//p' "$tmp/mac.log" | head -1)
    [ -n "$code" ] && break
    sleep 0.2
done
"$tmp/gap" "$tmp/mac/phone" "$code" "$tmp/stand-in" "$tmp/mac" 8821 > "$tmp/out" || { cat "$tmp/out" "$tmp/mac.log"; exit 1; }
diff -u "$here/tests/gap.out" "$tmp/out"
echo "ok: found again"
