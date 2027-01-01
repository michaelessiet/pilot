#!/bin/sh
# The app's own words to Pilot against a made-up Pilot (tests/phone_stand_in.uni) on this computer, twice:
# each message a request of its own, and all on one line as through the tunnel. UNI names the compiler.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
uni=${UNI:-"$here/uni"}
tmp=$(mktemp -d)
pid=
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
(cd "$here/.." && "$uni" build tests/phone_stand_in.uni -o "$tmp/stand-in") > "$tmp/stand-in.log" 2>&1 &
build=$!
(cd "$here" && "$uni" build tests/talk.uni -o "$tmp/talk") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
wait "$build" || { cat "$tmp/stand-in.log"; exit 1; }
for how in "" --line; do
    dir="$tmp/mac$how"
    (cd "$here/.." && exec "$tmp/stand-in" "$dir" --port 8811 $how) > "$tmp/log$how" 2>&1 &
    pid=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        code=$(sed -n 's/^code	//p' "$tmp/log$how" | head -1)
        [ -n "$code" ] && break
        sleep 0.2
    done
    "$tmp/talk" "$tmp/phone$how" "$code" > "$tmp/out$how" 2>&1 || true
    diff -u "$here/tests/talk.out" "$tmp/out$how" || { cat "$tmp/log$how"; exit 1; }
    if [ -n "$how" ]; then grep -q "^line	open from http://localhost" "$tmp/log$how" || { echo "no line was used"; exit 1; }; fi
    kill "$pid"; wait "$pid" 2>/dev/null || true
    echo "ok: ${how:-"a request each"}"
done
