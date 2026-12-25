#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/4] swift build"
swift build

echo "==> [2/4] swift test"
swift test

echo "==> [3/4] liteisland-bridge edge cases & latency budget (< 50 ms)"
BRIDGE_BIN="$(swift build --show-bin-path)/liteisland-bridge"
test -x "$BRIDGE_BIN"
python3 scripts/verify_bridge.py "$BRIDGE_BIN"

echo "==> [4/4] architecture & security boundary checks"
# Forbidden Screen Recording / unsafe shell patterns in Sources/
if grep -rnE "CGPreflightScreenCaptureAccess|CGRequestScreenCaptureAccess|SCShareableContent|/bin/sh.*-c" Sources/ 2>/dev/null; then
  echo "ERROR: Forbidden permission or shell interpolation pattern detected in Sources/"
  exit 1
fi

# AppleScript runs only through Command.appleScript, whose StaticString source cannot be interpolated.
if grep -rnE "NSAppleScript|osascript" Sources/ | grep -v '^Sources/LiteIslandFocus/Command.swift:'; then
  echo "ERROR: AppleScript must run through Command.appleScript in LiteIslandFocus"
  exit 1
fi

# Only providers and the app's wiring may name a specific agent. The one exception is the
# AgentKind declaration with its display metadata. `.pi` is matched only as a switch case,
# because `Double.pi` is legitimate in UI code.
AGENT_REFERENCES="$(grep -rsnE '\.(claude|codex|antigravity)\b|case \.pi\b' \
  Sources/LiteIslandCore Sources/LiteIslandTransport Sources/LiteIslandBridge \
  Sources/LiteIslandFocus Sources/LiteIslandChrome Sources/LiteIslandUI \
  | grep -v '^Sources/LiteIslandCore/SessionCard.swift:' || true)"
if [ -n "$AGENT_REFERENCES" ]; then
  echo "ERROR: Agent-specific code outside LiteIslandProviders:"
  echo "$AGENT_REFERENCES"
  exit 1
fi

echo "==> ALL VERIFICATION CHECKS PASSED"
