#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
mount="$stage/mount"
image="$stage/WattDeck.dmg"
attached=false
cleanup() {
    if [ "$attached" = true ]; then
        hdiutil detach "$mount" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT

mkdir "$stage/disk" "$mount"
ditto --norsrc --noextattr bin/WattDeck.app "$stage/disk/WattDeck.app"
ln -s /Applications "$stage/disk/Applications"
hdiutil create -quiet -volname WattDeck -fs HFS+ -format UDZO -srcfolder "$stage/disk" "$image"
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$image"
attached=true
app="$mount/WattDeck.app"
test "$(readlink "$mount/Applications")" = /Applications
codesign --verify --deep --strict "$app"
for binary in MacOS/WattDeck Helpers/wattdeck-probe; do
    archs=$(xcrun lipo -archs "$app/Contents/$binary")
    [[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]
done
test -s "$app/Contents/Resources/Metadata.appintents/extract.actionsdata"
test -x "$app/Contents/Helpers/wattdeck-schedule"
pkgutil --expand-full "$app/Contents/Resources/install.pkg" "$stage/install"
codesign --verify --strict "$stage/install/Scripts/engine"
test -s "$app/Contents/Resources/restore.pkg"
hdiutil detach -quiet "$mount"
attached=false
mkdir -p bin/release
mv "$image" bin/release/WattDeck.dmg
cd bin/release
shasum -a 256 WattDeck.dmg > WattDeck.dmg.sha256
