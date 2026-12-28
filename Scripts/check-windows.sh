#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --target HideFromShareCore >/dev/null
bin="$(swift build --show-bin-path)"
folder="$(mktemp -d "$PWD/.build/window-test.XXXXXX")"
trap 'rm -rf "$folder"' EXIT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" -I "$bin/Modules" \
    "$bin"/HideFromShareCore.build/*.swift.o Sources/HideFromShare/{Application,Capture,Output,Model,Panel,Brand}.swift \
    Tests/Fixtures/WindowControls.swift -o "$folder/check"
for mode in --shortcut --context; do
    "$folder/check" "$mode" "$@" | tee "$folder/result"
    grep -q 'PASS: termination requested' "$folder/result"
done
