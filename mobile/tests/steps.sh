#!/bin/sh
# Whether the names in the steps a simulator run follows (tests/ui/steps) are ones the app says, on this computer:
# around by itself, sheets, away and keyboard against a made-up Pilot.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
uni=${UNI:-"$here/uni"}
tmp=$(mktemp -d)
pid=
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
(cd "$here/.." && "$uni" build tests/phone_stand_in.uni -o "$tmp/stand-in") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
(cd "$here" && "$uni" build tests/steps.uni -o "$tmp/steps") > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
echo "around: $("$tmp/steps" "$tmp/none" "$here/tests/ui/steps/around.steps")"
port=8821
for what in sheets away keyboard; do
    (cd "$here/.." && exec "$tmp/stand-in" "$tmp/$what" --port "$port" --line) > "$tmp/$what.log" 2>&1 &
    pid=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        code=$(sed -n 's/^code	//p' "$tmp/$what.log" | head -1)
        [ -n "$code" ] && break
        sleep 0.3
    done
    echo "$what: $("$tmp/steps" "$tmp/$what/phone" "$here/tests/ui/steps/$what.steps" "$code")"
    kill "$pid"; wait "$pid" 2>/dev/null || true
    port=$((port + 1))
done
