#!/bin/sh
# Writes screen.dex: Screen.java compiled for Android, as ../../native/android/make_dex.sh does the app's.
set -e
here=$(cd "$(dirname "$0")" && pwd)
jar=${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
javac -Xlint:-options -source 8 -target 8 -g:none -bootclasspath "$jar" -d "$tmp" "$here/Screen.java"
(cd "$tmp" && dalvik-exchange --dex --output=screen.dex ./*.class)
cp "$tmp/screen.dex" "$here/screen.dex"
