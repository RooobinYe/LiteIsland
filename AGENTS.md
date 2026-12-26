# Agent Instructions

Before making architectural, behavioral, UI, or permission-related changes in this repository, read:

1. `docs/PRODUCT.md` — Scope, explicit non-goals, and per-agent integration rules
2. `docs/ARCHITECTURE.md` — Module boundaries, data flow, and architectural iron laws
3. `docs/DESIGN.md` — Native macOS 26+ Liquid Glass UI and onboarding standards
4. `docs/SECURITY.md` — Threat model, non-threats, and macOS permission / IPC rules
5. `docs/ROADMAP.md` — Milestone sequence and per-milestone verification gates

## Non-Negotiable Engineering Rules

- **Zero agent-specific logic in `LiteIslandCore`, `LiteIslandChrome`, or `LiteIslandUI`.** Every agent quirk lives exclusively inside its own provider under `Sources/LiteIslandProviders/<Agent>/`.
- **Provider-owned state machines only.** Providers consume raw events internally and publish immutable `[SessionCard]` snapshots via `AsyncStream`. `SessionHub` only merges and sorts snapshots.
- **Pure event-driven ownership.** Never add background discovery polling alongside hooks for the same agent. Transcript/JSONL files are read-only tail-window enrichment, never session-lifecycle authorities.
- **Fire-and-forget bridge (`< 5 ms`).** `liteisland-bridge` must never block waiting for UI or fail an agent hook; on any IPC error it exits `0` silently.
- **Capture focus context at hook time.** Collect terminal / tmux / Ghostty / PID routing metadata inside the bridge when the hook fires, rather than guessing later on click.
- **Follow the threat model in `docs/SECURITY.md`.** Never request Screen Recording, Full Disk Access, or root privileges. Pass dynamic values to `/usr/bin/osascript` via `argv`, never string interpolation. Do not over-engineer defenses for listed non-threats.
- **Keep it small.** Favor clarity, Swift 6 strict concurrency, and native macOS 26+ SwiftUI/AppKit APIs over compatibility layers or bloated settings UI.

## Verification

Use the repository `verify` skill (`.agents/skills/verify/SKILL.md`; `.claude/skills/verify` is a symlink to it) before finishing any non-trivial code change. At minimum, run:

```bash
./scripts/verify.sh
```

GitHub Actions runs the same script for every pull request, on the oldest supported macOS and Xcode.

### Lightweight Hard Budgets (Enforced Without Heavy Telemetry)
- **Bridge latency:** `< 50 ms` per invocation; always exits `0` on IPC failure.
- **Idle footprint:** `~0%` idle CPU (event-driven + `kqueue`, no polling timers) and `< 100 MB` resident memory.
- **Module discipline:** Keep `SessionHub` strictly a pure aggregator (zero agent-specific FSM logic); treat any source file growing past ~600–800 lines as a signal to review responsibilities rather than a hard failure.
- **Boundaries:** Zero agent-specific branching in `Core`/`Chrome`/`UI`; zero forbidden macOS TCC APIs.

## Commits & Pull Requests

- **Conventional Commits.** Commit messages and PR titles follow `<type>(<scope>): <summary>`, with the summary in the imperative and lowercase. Types: `feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `build`, `chore`. The scope is optional and names a module or area, such as `focus`, `chrome`, `setup`, or `bridge`.
- **Squash merge only.** Each PR becomes one commit on `main`, with the PR title as its subject, so the title must describe the whole change.
