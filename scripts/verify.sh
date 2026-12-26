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
# Every test target gets a process of its own, because tests that wait for programs would starve the
# time limits of others. They only read the finished build, which makes it safe to ignore its lock.
run_tests() {
  local log
  log="$(mktemp)"
  local status=0
  swift test --skip-build --ignore-lock --filter "^$1\\." >"$log" 2>&1 || status=1
  # At once, so that the output of parallel targets does not mix.
  cat "$log"
  rm -f "$log"
  [ "$status" -eq 0 ] || echo "ERROR: $1 failed"
  return "$status"
}
export -f run_tests
# The UI tests take the longest, so they start first.
{ echo LiteIslandUITests; ls Tests | grep -v '^LiteIslandUITests$'; } | xargs -P 3 -I{} bash -c 'run_tests {}'

# Runs alone, because other work would distort the latency.
echo "==> [4/4] liteisland-bridge edge cases & latency budget (< 50 ms)"
python3 scripts/verify_bridge.py .build/debug/liteisland-bridge

echo "==> ALL VERIFICATION CHECKS PASSED"
