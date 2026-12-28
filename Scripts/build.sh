#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/package dist
stage="$(mktemp -d "$PWD/.build/package/release.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/HideFromShare.app"
mkdir -p "$app/Contents"/{MacOS,Resources}
archs=(--arch "$(uname -m)")
if [[ "${1:-}" == "--universal" ]]; then archs=(--arch arm64 --arch x86_64); fi
swift build -c release "${archs[@]}" --product HideFromShare -Xswiftc -DHIDEFROMSHARE_BUNDLE
bin="$(swift build -c release "${archs[@]}" --show-bin-path)"
executable="$app/Contents/MacOS/HideFromShare"
# Keep the original debug symbols out of the release and leave SwiftPM's binary untouched.
xcrun strip -S -x -o "$executable" "$bin/HideFromShare"
if LC_ALL=C grep -aqF -e "$PWD/" -e "$HOME/" "$executable"; then
    echo "The release executable still contains a local build path." >&2
    exit 1
fi
if [[ "${1:-}" == "--universal" ]]; then
    xcrun lipo "$executable" -verify_arch arm64 x86_64
fi
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Expected a three-part version in Resources/Info.plist." >&2
    exit 1
fi
cp LICENSE "$app/Contents/Resources/LICENSE"
for locale in Sources/HideFromShareCore/Resources/*.lproj; do
    plutil -lint "$locale"/*.strings
    cp -R "$locale" "$app/Contents/Resources/"
done
swiftc -parse-as-library Sources/HideFromShare/Brand.swift Scripts/Icon.swift -o "$stage/icon"
"$stage/icon" "$stage/HideFromShare.iconset"
iconutil -c icns -o "$app/Contents/Resources/HideFromShare.icns" "$stage/HideFromShare.iconset"
bundle_id="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")"
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier "$bundle_id" --options runtime --timestamp=none "$app"
codesign --verify --strict --deep "$app"
ditto -c -k --keepParent --norsrc "$app" "$stage/HideFromShare.zip"
(cd "$stage" && shasum -a 256 HideFromShare.zip > HideFromShare.zip.sha256)
if [[ "${1:-}" == "--universal" ]]; then
    archive="HideFromShare-$version-macOS-universal.zip"
    cp "$stage/HideFromShare.zip" "$stage/$archive"
    (cd "$stage" && shasum -a 256 "$archive" > "$archive.sha256")
    # Validate the exact file that will be attached to the release.
    ditto -x -k "$stage/$archive" "$stage/unpacked"
    diff -qr "$app" "$stage/unpacked/HideFromShare.app"
    codesign --verify --strict --deep "$stage/unpacked/HideFromShare.app"
fi
# Replace the complete bundle so a previous build cannot leave stale resources.
if [[ -e dist/HideFromShare.app ]]; then mv dist/HideFromShare.app "$stage/previous.app"; fi
mv "$app" "$stage/HideFromShare.zip" "$stage/HideFromShare.zip.sha256" dist/
codesign --verify --strict --deep dist/HideFromShare.app
(cd dist && shasum -a 256 -c HideFromShare.zip.sha256)
if [[ "${1:-}" == "--universal" ]]; then
    mv "$stage/$archive" "$stage/$archive.sha256" dist/
    (cd dist && shasum -a 256 -c "$archive.sha256")
fi
echo "Built $PWD/dist/HideFromShare.app"
