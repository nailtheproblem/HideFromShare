#!/bin/bash
# Local simulation only. Compile the model and window controller against
# in-memory doubles. Do not compile the app entry point, capture or NSView.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work="$(mktemp -d "${TMPDIR:-/tmp}/hidefromshare-offline.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
swift build --target HideFromShareCore --scratch-path "$work/build" --jobs 2 >/dev/null
bin="$(swift build --scratch-path "$work/build" --show-bin-path)"
sed -e 's/^import AppKit$/import Foundation/' -e 's/^import ScreenCaptureKit$/import Combine/' \
    -e '/^import UniformTypeIdentifiers$/d' Sources/HideFromShare/Model.swift > "$work/Model.swift"
{
    echo 'import Foundation'
    echo 'import HideFromShareCore'
    sed -n '/^extension NSWindow.StyleMask {/,/^}/p; /^extension NSWindow {/,/^}/p' Sources/HideFromShare/Output.swift
    echo '@MainActor'
    sed -n '/^final class OutputWindow: /,/^}/p' Sources/HideFromShare/Output.swift
} > "$work/Output.swift"
if grep -E '^import (AppKit|SwiftUI|ScreenCaptureKit|CoreGraphics|Carbon)' "$work"/*.swift Tests/Fixtures/Offline/*.swift; then
    echo 'Unexpected platform dependency in offline test.' >&2
    exit 2
fi
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" -I "$bin/Modules" \
    "$bin"/HideFromShareCore.build/*.swift.o "$work"/*.swift Tests/Fixtures/Offline/*.swift -o "$work/check"
nm -u "$work/check" > "$work/imports"
if grep -E 'CG(PreflightScreenCaptureAccess|RequestScreenCaptureAccess|WindowList|DisplayIsBuiltin|DisplayIsInMirrorSet)|NSWorkspace|NSScreen|SCShareableContent|NSRunningApplication|NSOpenPanel|NSApplicationMain|NSApplicationActivate|_NSApp$|_OBJC_CLASS_\$_(NSUserDefaults|NSWindow)' "$work/imports"; then
    echo 'Unexpected host API in offline test.' >&2
    exit 2
fi
"$work/check"
