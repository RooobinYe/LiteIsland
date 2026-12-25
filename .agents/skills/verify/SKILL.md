---
name: verify
description: "Verify a change to LiteIsland end-to-end by building, running unit tests, stress-testing liteisland-bridge against edge cases and latency budgets, checking architectural/security boundaries, and (for UI changes) inspecting rendered visual snapshots. Use before finishing any non-trivial code change, but not for pure doc edits."
user-invocable: true
---

# Verify LiteIsland Changes

Run everything from the repository root. Never claim a change works based on reading code alone—run the built artifacts and try to break them.

## 1. Automated Verification Gate

Run the repository verification script:

```bash
./scripts/verify.sh
```

This checks:
1. **Build & Unit Tests**: `swift build` and `swift test` (including Swift 6 strict concurrency).
2. **Bridge Edge Cases & Latency Budget (`< 50 ms`)**: Runs the real built `liteisland-bridge` binary against:
   - Missing socket (must exit `0` silently within `< 50 ms`).
   - Empty stdin, malformed JSON, and oversized (`> 256 KB`) input (must exit `0` cleanly without crashing).
   - A hung server that listens but never accepts.
   - Rapid sequential invocations (all delivered, in order).
   - A caller that never closes stdin (must exit `0` through the 250 ms safety net).
3. **Architecture & Security Boundaries**:
   - No agent-specific code inside `LiteIslandCore`, `LiteIslandTransport`, `LiteIslandBridge`, `LiteIslandFocus`, `LiteIslandChrome`, or `LiteIslandUI`.
   - No Screen Recording / forbidden TCC APIs.
   - No string-interpolated `osascript` or `/bin/sh -c` calls.

## 2. Targeted Edge-Case Probing (Change-Specific)

Based on what you changed, actively try to break it:
- **Provider / FSM change**: Replay both happy-path and adversarial `.jsonl` fixtures (duplicate `Stop`, out-of-order events, killed PID / `kqueue` exit, unknown/drifted JSON fields).
- **Focus routing change**: Test with tricky paths/titles containing spaces, single/double quotes, and backslashes to verify `argv` quoting holds.
- **UI / Onboarding / NotchChrome change**: Render visual snapshots of the affected views (collapsed, expanded, resting vs. hover, onboarding steps) to PNG with `LITEISLAND_SNAPSHOT_DIR=<folder> swift test --filter VisualSnapshotTests` and inspect the images directly to catch clipped text, broken concentric radii, or poor contrast.

## 3. Report

In your final response, concisely report:
- Exactly which commands/checks you ran.
- Key observed metrics (test pass count, bridge exit code & elapsed ms, any warnings).
- If anything failed to build, start, or meet a budget, quote the exact error rather than guessing.
