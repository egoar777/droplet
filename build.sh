#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
destination="${1:-$project/build/Droplet.app}"
mode="${2:-release}"
workspace="$(mktemp -d)"
trap 'rm -rf "$workspace"' EXIT

if [[ "$mode" == "debug" ]]; then
    targets=( "$(uname -m)" )
    flags=( -Onone -g -D DEBUG )
else
    targets=( arm64 x86_64 )
    flags=( -O )
fi
mkdir -p "$destination/Contents/MacOS" "$destination/Contents/Resources"
cp "$project/Resources/Info.plist" "$destination/Contents/Info.plist"
if [[ "$mode" == "debug" ]]; then
    plutil -replace CFBundleIdentifier -string local.droplet.voicenotes.debug "$destination/Contents/Info.plist"
fi
if [[ -f "$project/Resources/Droplet.icns" ]]; then
    cp "$project/Resources/Droplet.icns" "$destination/Contents/Resources/Droplet.icns"
fi

executables=()
for arch in "${targets[@]}"; do
    binary="$workspace/Droplet-$arch"
    xcrun swiftc -target "$arch-apple-macosx26.0" -swift-version 5 -file-prefix-map "$project=." \
        "${flags[@]}" "$project"/Sources/*.swift -o "$binary"
    executables+=( "$binary" )
done
xcrun lipo -create "${executables[@]}" -output "$destination/Contents/MacOS/Droplet"
codesign --force --sign - --timestamp=none "$destination"
codesign --verify --strict "$destination"
