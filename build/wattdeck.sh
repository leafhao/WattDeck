#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app=bin/WattDeck.app/Contents
mkdir -p "$app/MacOS" "$app/Helpers" "$app/Resources"
export MACOSX_DEPLOYMENT_TARGET=14.0
go build -trimpath -o "$app/Helpers/wattdeck-probe" ./cmd/wattdeck-probe
bash build/wattdeck-engine.sh "$app/Resources"
bash build/wattdeck-ui.sh "$app"
cp macos/WattDeck/Info.plist "$app/Info.plist"
cp macos/Resources/WattDeck.icns "$app/Resources/WattDeck.icns"
cp LICENSE "$app/Resources/LICENSE"
codesign --force --sign - "$app/Helpers/wattdeck-probe"
codesign --force --sign - bin/WattDeck.app
codesign --verify --deep --strict bin/WattDeck.app
