#!/bin/bash
# Install only a verified build, in the current user's Applications folder.
set -euo pipefail
cd "$(dirname "$0")/.."
app=HideFromShare.app
folder="$HOME/Applications"
target="$folder/$app"
mkdir -p "$folder"
stage="$(mktemp -d "$folder/.hidefromshare-install.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
ditto "dist/$app" "$stage/$app"
codesign --verify --strict --deep "$stage/$app"
swift - "$stage/$app" "$target" <<'SWIFT'
import AppKit
import Darwin

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let source = CommandLine.arguments[1]
let target = CommandLine.arguments[2]
let identifier = "app.garim.mac"
guard Bundle(path: source)?.bundleIdentifier == identifier else { fail("Unexpected application identifier.") }
guard NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else {
    fail("Quit HideFromShare before installing another copy.")
}

let exists = FileManager.default.fileExists(atPath: target)
if exists {
    guard (try? URL(fileURLWithPath: target).resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
          Bundle(path: target)?.bundleIdentifier == identifier else {
        fail("An unrelated item already exists at " + target)
    }
}
// The staged copy and the destination are on the same volume. On failure
// the previous application stays in place.
guard renamex_np(source, target, UInt32(exists ? RENAME_SWAP : RENAME_EXCL)) == 0 else {
    fail("Installation failed. " + String(cString: strerror(errno)))
}
SWIFT
codesign --verify --strict --deep "$target"
printf 'Installed %s\n' "$target"
