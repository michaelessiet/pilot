#!/bin/sh
# Runs a script of steps (PilotUITests.swift says which) on a booted simulator, against Pilot Trial as it is
# installed there: `./uni run:ios` from mobile/ installs it, and may keep running it for its lines.
#
#     sh mobile/tests/ui/run.sh SIMULATOR_ID SCRIPT PICTURES_DIR [TOLD_FILE]
#
# APP=host drives the plain text view of the tests' own app instead, to compare. Builds the tests once into PICTURES_DIR/build; nothing is installed on this Mac.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
sim=$1; script=$(cd "$(dirname "$2")" && pwd)/$(basename "$2"); out=$(mkdir -p "$3" && cd "$3" && pwd); told=${4:-$out/told}
cd "$here"
[ -d PilotUITests.xcodeproj ] || python3 make_project.py
if [ ! -d "$out/build/Build/Products" ]; then
    xcodebuild build-for-testing -project PilotUITests.xcodeproj -scheme PilotUITests -destination "id=$sim" -derivedDataPath "$out/build" > "$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
fi
TEST_RUNNER_APP="${APP:-}" TEST_RUNNER_SCRIPT="$script" TEST_RUNNER_SHOTS="$out" TEST_RUNNER_TOLD="$told" xcodebuild test-without-building -project PilotUITests.xcodeproj -scheme PilotUITests -destination "id=$sim" -derivedDataPath "$out/build" -only-testing:PilotUITests/PilotUITests/testScript > "$out/test.log" 2>&1 && ok=1 || ok=0
grep -E '^STEP|^VALUE|^MARK|NOKEY|error:|failed|\*\* TEST' "$out/test.log" | sed 's/^/  /'
[ $ok = 1 ]
