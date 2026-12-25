#!/usr/bin/env bash
# Builds .build/LiteIsland.app, signed so that macOS keeps its permissions across rebuilds.
#
# SIGN_IDENTITY overrides the certificate, and "-" signs ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."

APP=".build/LiteIsland.app"
LOCAL_IDENTITY="LiteIsland Local Signing"

# Prints the SHA-1 of the first certificate with this name. Self-signed ones never count as valid
# for `find-identity -v`, but codesign accepts them.
find_identity() {
  security find-identity -p codesigning | awk -v name="\"$1" 'index($0, name) { print $2; exit }'
}

echo "==> Building"
swift build -c release --arch arm64 --product LiteIsland
swift build -c release --arch arm64 --product liteisland-bridge
PRODUCTS="$(swift build -c release --arch arm64 --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$PRODUCTS/LiteIsland" "$APP/Contents/MacOS/"
cp "$PRODUCTS/liteisland-bridge" "$APP/Contents/Helpers/"
cp Info.plist "$APP/Contents/"
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --platform macosx --target-device mac --minimum-deployment-target 26.0 \
  --output-partial-info-plist .build/AppIcon.plist \
  --output-format human-readable-text --errors --warnings >/dev/null
test -s "$APP/Contents/Resources/Assets.car"

if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY="$(find_identity "$LOCAL_IDENTITY")"
  [ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="$(find_identity "Apple Development")"
fi
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="-"
  echo "WARNING: No certificate found, so macOS will ask for all permissions again after every build."
  echo "         Run ./scripts/create-signing-identity.sh once to avoid that."
fi

echo "==> Signing with $SIGN_IDENTITY"
# From the inside out, because the app's signature covers the helper's.
codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/liteisland-bridge"
codesign --force --options runtime --entitlements LiteIsland.entitlements --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Done: $APP"
