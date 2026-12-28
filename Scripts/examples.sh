#!/bin/bash
# Render synthetic app panels and sample frames locally. Publishing is separate.
set -euo pipefail
cd "$(dirname "$0")/.."
swift run HideFromShare --snapshots "$@"
bin="$(swift build --show-bin-path)"
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.2" -I "$bin/Modules" \
    "$bin"/HideFromShareCore.build/*.swift.o Tests/Fixtures/ShareExample.swift -o .build/share-example
.build/share-example
echo 'Wrote sample windows and frames to .build/shots/'
