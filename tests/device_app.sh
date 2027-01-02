#!/bin/sh
# Makes a small app for an iPhone simulator at $1 (a folder ending in .app), to try Pilot Code's
# simulators with: a button that counts, a field that says back what is typed, and a long list.
#   sh tests/device_app.sh /tmp/Check.app
set -eu
app=$1
rm -rf "$app"
mkdir -p "$app"
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
cat > "$src/App.swift" <<'S'
import SwiftUI

@main
struct Check: App {
    @State var taps = 0
    @State var text = ""
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Text("Tapped \(taps) times").font(.title)
                Button("Count") { taps += 1 }.buttonStyle(.borderedProminent).controlSize(.large)
                TextField("Type here", text: $text).textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never)
                Text("You typed: \(text)")
                List(1..<200) { Text("Row \($0)") }
            }.padding()
        }
    }
}
S
cat > "$app/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.pilot.check</string>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundleName</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>UILaunchScreen</key><dict/>
</dict></plist>
P
xcrun --sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" "$src/App.swift" -o "$app/Check"
codesign --force --sign - "$app"
echo "$app"
