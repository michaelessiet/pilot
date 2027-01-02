#!/bin/sh
# Writes mobile/native/android/classes.dex: the Java beside this file, compiled for Android, which the app carries
# (`[app.android] code` in ../../uni.toml). It is kept in the repository, so that building the app needs no Java
# compiler. On Debian and Ubuntu it takes a JDK, dalvik-exchange and libandroid-23-java, whose classes are Android
# 6's: what is newer is looked for as the app runs. With `--check`, says whether the kept file is this Java's.
set -e
here=$(cd "$(dirname "$0")" && pwd)
jar=${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/classes"
javac -Xlint:-options -source 8 -target 8 -g:lines -bootclasspath "$jar" -d "$tmp/classes" "$here"/pilot/phone/*.java
dalvik-exchange --dex --output="$tmp/classes.dex" "$tmp/classes"
if [ "$1" = --check ]; then
    cmp "$tmp/classes.dex" "$here/classes.dex" && echo "classes.dex is up to date"
else
    cp "$tmp/classes.dex" "$here/classes.dex"
fi
