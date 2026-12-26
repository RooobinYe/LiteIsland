#!/usr/bin/env bash
# Builds, tests, and checks everything. Arguments are passed on to `swift build`.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/4] architecture & security boundary checks"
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

echo "==> [2/4] swift build"
swift build --build-tests "$@"

echo "==> [3/4] swift test"
# The UI tests mostly wait for animations, so they run alongside all others. Both only read the
# finished build, which makes it safe to ignore its lock.
UI_LOG="$(mktemp)"
trap 'rm -f "$UI_LOG"' EXIT
swift test --skip-build --ignore-lock --filter '^LiteIslandUITests\.' >"$UI_LOG" 2>&1 &
UI_TESTS=$!
FAILED=0
swift test --skip-build --ignore-lock --skip '^LiteIslandUITests\.' || FAILED=1
wait "$UI_TESTS" || FAILED=1
cat "$UI_LOG"
if [ "$FAILED" -ne 0 ]; then
  echo "ERROR: Tests failed"
  exit 1
fi

# Runs alone, because other work would distort the latency.
echo "==> [4/4] liteisland-bridge edge cases & latency budget (< 50 ms)"
python3 scripts/verify_bridge.py .build/debug/liteisland-bridge

echo "==> ALL VERIFICATION CHECKS PASSED"
