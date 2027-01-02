#!/bin/sh
# The app against a made-up Pilot (tests/phone_stand_in.uni) on this computer: its words to it alone (talk.uni),
# then the whole app by touch (whole.uni); each twice, a request for each message and all on one line as
# through the tunnel. `check.sh whole` runs one of them. Last, the look around the app has without any Mac
# (around.uni, code_around.uni). UNI names another compiler than the pinned one.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
uni=${UNI:-"$here/uni"}
tmp=$(mktemp -d)
pid=
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
(cd "$here/.." && "$uni" build tests/phone_stand_in.uni -o "$tmp/stand-in") > "$tmp/stand-in.log" 2>&1 &
build=$!
(cd "$here" && "$uni" build tests/talk.uni -o "$tmp/talk") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
(cd "$here" && "$uni" build tests/whole.uni -o "$tmp/whole") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
(cd "$here" && "$uni" build tests/around.uni -o "$tmp/around") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
(cd "$here" && "$uni" build tests/code_around.uni -o "$tmp/code_around") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
wait "$build" || { cat "$tmp/stand-in.log"; exit 1; }
port=8811
cp "$here/../assets/icon.png" "$tmp/shed.png"
export PILOT_PICK="$tmp/shed.png"
for what in ${*:-talk whole}; do
    for how in "" --line; do
        dir="$tmp/mac-$what$how"
        (cd "$here/.." && exec "$tmp/stand-in" "$dir" --port "$port" $how) > "$dir.log" 2>&1 &
        pid=$!
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
            code=$(sed -n 's/^code	//p' "$dir.log" | head -1)
            [ -n "$code" ] && break
            sleep 0.2
        done
        "$tmp/$what" "$dir/phone" "$code" > "$dir.out" 2>&1 || true
        diff -u "$here/tests/$what.out" "$dir.out" || { cat "$dir.log"; exit 1; }
        if [ -n "$how" ]; then grep -q "^line	open from http://localhost" "$dir.log" || { echo "no line was used"; exit 1; }; fi
        kill "$pid"; wait "$pid" 2>/dev/null || true
        port=$((port + 1))
        echo "ok: $what, ${how:-"a request each"}"
    done
done
"$tmp/around" > "$tmp/around.out" 2>&1 || true
diff -u "$here/tests/around.out" "$tmp/around.out" || exit 1
echo "ok: around, no Mac"
"$tmp/code_around" > "$tmp/code_around.out" 2>&1 || true
diff -u "$here/tests/code_around.out" "$tmp/code_around.out" || exit 1
echo "ok: around Pilot Code, no Mac"
(cd "$here" && "$uni" build tests/crash.uni -o "$tmp/crash") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
for how in panic deep fault abort fine; do
    (ulimit -c 0; "$tmp/crash" "$tmp/last" $how) > /dev/null 2>&1 || true
    echo "$how: $("$tmp/crash" "$tmp/last" read | tr '\n' ' ' | sed 's/ at 0x[0-9a-f]*//')"
done > "$tmp/crash.out"
diff -u "$here/tests/crash.out" "$tmp/crash.out" || exit 1
echo "ok: the last crash is kept"
(cd "$here" && "$uni" test app/qr_read.uni) > "$tmp/qr.out" 2>&1 || { cat "$tmp/qr.out"; exit 1; }
echo "ok: the code on the Mac's screen is read (Android)"
cc -O2 -I "$here/native" "$here/tests/rgba.c" -o "$tmp/rgba" && "$tmp/rgba" 2> /dev/null
