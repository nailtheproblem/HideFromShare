#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --target HideFromShareCore >/dev/null
bin="$(swift build --show-bin-path)"
folder="$(mktemp -d "$PWD/.build/probe.XXXXXX")"
trap 'rm -rf "$folder"' EXIT
swiftc -parse-as-library Tests/Fixtures/ColorApp.swift -o "$folder/ColorApp"
for role in public secret; do
    app="$folder/$role.app"
    mkdir -p "$app/Contents/MacOS"
    cp "$folder/ColorApp" "$app/Contents/MacOS/"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.garim.probe.$role</string>
<key>CFBundleExecutable</key><string>ColorApp</string>
<key>CFBundleName</key><string>HideFromShare $role test</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
    codesign -s - --force "$app" 2>/dev/null
done
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" -I "$bin/Modules" \
    "$bin"/HideFromShareCore.build/*.swift.o Sources/HideFromShare/{Application,Capture,Output,Model,Panel,Brand}.swift \
    Tests/Fixtures/Integration.swift -o "$folder/test"
"$folder/test" "$folder" "$@"
