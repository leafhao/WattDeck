#!/bin/bash
set -eu
resources="$1"
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw macos/WattDeck/Info.plist)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
engine='/Library/Application Support/WattDeck/Engine'
mkdir -p "$stage"/{install,restore}
go build -trimpath -tags brew -ldflags "-X 'main.unixSocketPath=$engine/control.sock' -X 'main.configPath=$engine/config.json' -X github.com/charlie0129/batt/pkg/version.Version=WattDeck-$version" -o "$stage/install/engine" ./cmd/batt
codesign -fs - "$stage/install/engine"
cp macos/Engine/engine.plist "$stage/install/"
for action in install restore; do
    cp macos/Engine/manage "$stage/$action/manage"
    printf '#!/bin/sh\n[ "$3" = "/" ] || exit 1\nexec "$(dirname "$0")/manage" %s\n' "$action" > "$stage/$action/postinstall"
    chmod 0755 "$stage/$action/"{manage,postinstall}
    pkgbuild --nopayload --scripts "$stage/$action" --identifier "io.github.leafhao.WattDeck.$action" --version "$version" "$resources/$action.pkg"
done
