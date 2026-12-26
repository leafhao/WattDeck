#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/WattDeck.app/Contents"
mkdir -p "$app/MacOS" "$app/Helpers" "$app/Resources"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CGO_ENABLED=1
export GOARCH=arm64
go build -trimpath -o "$stage/probe-arm64" ./cmd/wattdeck-probe
GOARCH=amd64 go build -trimpath -o "$stage/probe-x86_64" ./cmd/wattdeck-probe
xcrun lipo -create "$stage/probe-arm64" "$stage/probe-x86_64" -output "$app/Helpers/wattdeck-probe"
bash build/wattdeck-engine.sh "$app/Resources"
bash build/wattdeck-ui.sh "$app"
cp macos/WattDeck/Info.plist "$app/Info.plist"
cp macos/Resources/WattDeck.icns "$app/Resources/WattDeck.icns"
cp LICENSE "$app/Resources/LICENSE"
codesign --force --sign - "$app/Helpers/wattdeck-probe"
codesign --force --sign - "$stage/WattDeck.app"
codesign --verify --deep --strict "$stage/WattDeck.app"
mkdir -p bin
if [ -d bin/WattDeck.app ]; then mv bin/WattDeck.app "$stage/previous.app"; fi
mv "$stage/WattDeck.app" bin/WattDeck.app
