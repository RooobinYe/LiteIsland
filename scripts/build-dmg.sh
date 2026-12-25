#!/usr/bin/env bash
# Builds LiteIsland.app and packs it into .build/LiteIsland-<version>.dmg.
set -euo pipefail

cd "$(dirname "$0")/.."
./scripts/build-app.sh

VERSION="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
DMG=".build/LiteIsland-$VERSION.dmg"
CONTENT="$(mktemp -d)"
trap 'rm -rf "$CONTENT"' EXIT

echo "==> Packing $DMG"
ditto .build/LiteIsland.app "$CONTENT/LiteIsland.app"
ln -s /Applications "$CONTENT/Applications"
hdiutil create -quiet -ov -format UDZO -volname LiteIsland -srcfolder "$CONTENT" "$DMG"

echo "==> Done: $DMG"
