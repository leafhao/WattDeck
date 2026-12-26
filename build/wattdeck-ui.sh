#!/bin/bash
set -eu
app="$1"
target=arm64-apple-macos14.0
# Xcode ships the App Intents metadata extractor. The app itself needs no Xcode at runtime.
if ! xcrun --find appintentsmetadataprocessor >/dev/null 2>&1 && [ -d /Applications/Xcode.app ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
xcrun swiftc -O -target "$target" macos/Scheduler/main.swift macos/WattDeck/{ScheduleStore,Control}.swift -o "$app/Helpers/wattdeck-schedule"
codesign --force --sign - "$app/Helpers/wattdeck-schedule"
processor="$(xcrun --find appintentsmetadataprocessor)"
toolchain="$(dirname "$(dirname "$(dirname "$processor")")")"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
plutil -extract constValueProtocols json -o "$stage/protocols.json" "$toolchain/usr/share/swift/SwiftConstantValues/AppIntents.json"
xcrun swiftc -O -whole-module-optimization -parse-as-library -module-name WattDeck -target "$target" \
    -emit-const-values-path "$stage/WattDeck.swiftconstvalues" \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$stage/protocols.json" \
    macos/WattDeck/*.swift -o "$stage/WattDeck-arm64"
printf '%s\n' "$PWD"/macos/WattDeck/*.swift > "$stage/sources"
printf '%s\n' "$stage/WattDeck.swiftconstvalues" > "$stage/values"
"$processor" --output "$app/Resources" --module-name WattDeck --toolchain-dir "$toolchain" \
    --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | tail -1 | awk '{print $NF}')" \
    --platform-family macOS --deployment-target 14.0 --target-triple "$target" \
    --source-file-list "$stage/sources" --swift-const-vals-list "$stage/values" --binary-file "$stage/WattDeck-arm64"

xcrun swiftc -O -whole-module-optimization -parse-as-library -module-name WattDeck \
    -target x86_64-apple-macos14.0 macos/WattDeck/*.swift -o "$stage/WattDeck-x86_64"
xcrun lipo -create "$stage/WattDeck-arm64" "$stage/WattDeck-x86_64" -output "$app/MacOS/WattDeck"
