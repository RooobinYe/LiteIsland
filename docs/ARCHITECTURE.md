# Architecture Specification — LiteIsland

## 1. Platform & Toolchain

* **Minimum OS:** **macOS 26.0+** (Liquid Glass native APIs, concentric corner geometry, Swift 6 strict concurrency).
* **Progressive macOS 27+ Enhancements:** Guard optional macOS 27 refinements (such as the System Settings guide for the 27.3 permission) with `if #available(macOS 27, *)` while keeping macOS 26 as the baseline.
* **Language & Concurrency:** Swift 6 (`swift-tools-version: 6.2`), `Sendable` value types across module boundaries, Swift `actor` isolation for every provider and hub, `@MainActor @Observable` view state for UI.
* **Coexistence with `CodeIsland`:**
  * Bundle ID: `com.rooobinye.liteisland`
  * IPC Socket: `~/Library/Application Support/LiteIsland/run/ipc.sock`
  * Bridge binary: `liteisland-bridge`
  * Pi extension folder: `~/.pi/agent/extensions/pi-liteisland/`
  * Zero file/socket/defaults overlap with `CodeIsland`, allowing both apps to run side by side during development.

---

## 2. High-Level Data Flow

```text
┌───────────────────┐   ┌───────────────────┐   ┌───────────────────┐   ┌───────────────────┐
│  Claude (CLI/App) │   │  Codex (CLI/App)  │   │    Antigravity    │   │        Pi         │
└─────────┬─────────┘   └─────────┬─────────┘   └─────────┬─────────┘   └─────────┬─────────┘
          │ hook                  │ hook                  │ hook                  │ extension
          ▼                       ▼                       ▼                       │
   ┌──────────────────────────────────────────────────────────────────┐           │
   │  liteisland-bridge (fire-and-forget NDJSON, <5ms, captures TTY,  │           │
   │  Ghostty/tmux env, process ancestry -> HookContext)              │           │
   └──────────────────────────────┬───────────────────────────────────┘           │
                                  └───────────────────────┬───────────────────────┘
                                                          ▼
                                  Unix Socket (~/Library/Application Support/LiteIsland/run/ipc.sock)
                                                          │
                                                          ▼
                                         ┌────────────────────────────────┐
                                         │    LiteIslandTransport         │
                                         │  - NDJSON Framing              │
                                         │  - Optional 30s Event Recorder │
                                         │  - Fixture Replay Injector     │
                                         └────────────────┬───────────────┘
                                                          │ RawHookEnvelope (by agent)
                    ┌─────────────────────┬───────────────┴───────────────┬─────────────────────┐
                    ▼                     ▼                               ▼                     ▼
          ┌──────────────────┐  ┌──────────────────┐            ┌──────────────────┐  ┌──────────────────┐
          │  ClaudeProvider  │  │  CodexProvider   │            │ AntigravityProv. │  │    PiProvider    │
          │  (actor)         │  │  (actor)         │            │  (actor)         │  │  (actor)         │
          │  - Private FSM   │  │  - Private FSM   │            │  - Private FSM   │  │  - Private FSM   │
          │  - kqueue PID    │  │  - kqueue PID    │            │  - Bg task guard │  │  - Direct model  │
          │  - Tail reader   │  │  - Tail reader   │            │  - Bundle target │  │  - Extension     │
          │  - Drift check   │  │  - Drift check   │            │  - Drift check   │  │  - Drift check   │
          └────────┬─────────┘  └────────┬─────────┘            └────────┬─────────┘  └────────┬─────────┘
                   │ AsyncStream<[SessionCard]> (immutable projections)                        │
                   └─────────────────────┴───────────────┬───────────────┴─────────────────────┘
                                                         ▼
                                         ┌────────────────────────────────┐
                                         │      SessionHub (actor)        │
                                         │   ~100 LOC merge & sort only   │
                                         │   ZERO agent-specific logic    │
                                         └────────────────┬───────────────┘
                                                          │ droppingRested(): hides sessions after 30 min of rest
                                                          ▼
                                         ┌────────────────────────────────┐
                                         │   IslandViewModel (@Observable)│
                                         │   NotchChrome + IslandUI       │
                                         └────────────────────────────────┘
```

---

## 3. Six Architectural Iron Laws

### Law 1 — Zero Agent Awareness in Core, Chrome, and UI
`LiteIslandCore`, `LiteIslandChrome`, and `LiteIslandUI` must never branch on agent-specific semantics (`if agent == .codex`, `case "antigravity"`). The only shared identifier is a small `AgentKind` enum for display metadata (name, icon, accent badge).

### Law 2 — Provider-Owned Private State Machines → Immutable Projections
Each agent owns its complete internal state machine inside its own `actor`. Quirks (silent thinking, background compaction, guardian filtering, background task Stop retention) never leak into `SessionHub`. Each provider emits session state only as immutable `[SessionCard]` snapshots over `AsyncStream`; schema drift travels on a separate diagnostic stream (Law 6).

A card is `.waiting` only if the agent says explicitly that it waits for the user. Providers never infer it from settings, transcripts, or timing. While a signal may mean something else, the card stays `.thinking`.

What does not depend on the agent exists once, next to the providers:
* `SessionTracking` publishes cards, runs the silence timers, watches processes, and reads transcripts. The meaning of an event stays with the agent's own `AgentSession`.
* `HookPayload`, `CardText`, and `TranscriptTail` decode payloads, shorten text, and read the end of a transcript.
* `OwnedFolder` installs and removes a folder that carries LiteIsland's mark, and never touches one without it. `AtomicFile` replaces single files.

A quirk of one agent belongs into its folder, never into these as a flag.

### Law 3 — Strict Fire-and-Forget Transport (`< 5 ms`)
Because LiteIsland never blocks agents for interactive approvals, `liteisland-bridge` is strictly one-way:
1. Read stdin to EOF, so the agent never sees a broken pipe. A 250 ms safety net covers callers that never close stdin; it is the only case allowed past the 50 ms budget.
2. Capture a `HookContext`: raw facts only, no conclusions and no knowledge of specific agents.
   * `hostPID`: the first ancestor that is **not a shell**, because hooks usually run through `sh -c`; never plain `getppid()`.
   * `bundleIdentifier`: the app at the root of the process ancestry, falling back to `__CFBundleIdentifier`. The variable alone is not enough: Codex Desktop strips it, and tmux servers inherit a stale one.
   * `tty`, `cwd`, `TERM_PROGRAM`, tmux pane + server socket, Ghostty surface ID.
   * `environment`: only variables the provider's installer names with `--capture-env <variable>` in the hook command. This is how agent-specific IDs reach a provider without the bridge knowing about them.
3. Wrap in a single NDJSON `RawHookEnvelope`. An event whose encoded line exceeds `256 KB` is dropped whole, never truncated into malformed JSON.
4. Connect to the Unix socket, write, and close within 30 ms, then exit `0` without printing anything.
5. If LiteIsland is not running, exit `0` silently. Never break an agent hook.

The wire format is defined once, in `HookWire`, and is identical for the bridge, the Pi extension, and `.jsonl` fixtures:

```json
{"agent":"pi","eventName":"agent_settled","capturedAt":1766650000000,"payloadJSON":"{}","context":{"hostPID":123,"tty":"/dev/ttys003","cwd":"/repo"}}
```

Every `context` field is optional. `HookContext.defaultFocusTarget` derives the jump target (a terminal tab if there is a TTY, otherwise the desktop app); providers override it when they know an exact conversation, by adding a `DeepLink` with a fixed prefix and a validated ID.

`capturedAt` is milliseconds since 1970, stamped by the sender. The server drains connections in accept order, so consecutive hooks stay ordered even though each one is a separate process.

### Law 4 — Single Ownership Model (No Polling vs. Hook Races)
Every provider has exactly one lifecycle authority (hooks or extension). Transcript/JSONL readers are strictly **read-only tail-window extractors** (reading only the last N KB of a file to populate `SessionExchange`) and may never create or resurrect sessions on their own.

### Law 5 — Kernel-Grade Liveness (Zero Zombie Cards)
* For CLI sessions with a known host PID, attach a `DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit)` (`kqueue`, zero polling overhead) so dead terminals/processes immediately settle or evict their cards.
* Desktop hosts have a `hostPID` too, but Codex Desktop's app-server and Antigravity's `language_server` serve many sessions from one process: its exit settles all of them, and its survival proves nothing about a single session.
* Codex CLI does the same for all terminals, in a background server that outlives them. `CodexProvider` therefore watches the terminal's own `codex` process as well: its exit evicts a resting card, while a running turn still completes.
* Every `.thinking` session carries a provider-defined liveness ceiling; if no heartbeat/event/tail delta occurs beyond the ceiling, transition cleanly instead of hanging forever.

### Law 6 — Built-In Drift Detection & Event Replay
To prevent recorded test fixtures from going stale when upstream agents update:
* Providers parse incoming JSON tolerantly and emit a `SchemaDriftEvent` whenever they encounter unknown event types, missing expected fields, or unexpected state transitions.
* Drift is published on `SessionProvider.driftEvents()`, separate from `snapshots()`. The Diagnostics menu consumes it directly; `SessionHub` never sees it. Events name the unexpected field or event but never carry payload values.
* The transport layer supports an on-demand **30-second live capture** (size-bounded, dropping the oldest events first; nothing is retained outside an explicit capture) that exports a sanitized `.jsonl` fixture on demand, plus a **Replay mode** that feeds any `.jsonl` fixture directly into providers for instant offline UI/FSM verification.

### Click-to-Focus Routing
`FocusRouter` first selects the exact spot, then activates the app, so a click still reaches the right app when the exact tab is gone or a permission is missing.
* **Terminal tabs** are identified by TTY alone. Selecting one still takes a script per terminal, because each has its own scripting interface; `TerminalTab` holds them in a table with Ghostty (1.4 or later) as the only entry. Any other terminal is just activated, without a list of known ones. `GHOSTTY_SURFACE_ID` is no help, because Ghostty's scripting interface uses different IDs.
* **Desktop apps** are opened like a click in the Dock, which also unhides them, switches Spaces, and reopens a closed main window. A deep link then opens the conversation, or a window hint picks the window through Accessibility.
* **Apps that have quit:** a desktop app is launched again, a terminal is not. It can quit at any moment, so its script checks first, and the activation is tied to the running process.

---

## 4. Target & Directory Layout

Target codebase size: **~3,000–5,000 lines of Swift** (excluding tests).

```text
LiteIsland/
├── Package.swift
├── Info.plist
├── LiteIsland.entitlements
├── AppIcon.icon/               # Icon Composer document (placeholder)
├── scripts/                    # verify.sh, build-app.sh, build-dmg.sh, create-signing-identity.sh
├── AGENTS.md
├── docs/
│   ├── PRODUCT.md
│   ├── ARCHITECTURE.md
│   ├── DESIGN.md
│   ├── SECURITY.md
│   └── ROADMAP.md
├── Sources/
│   ├── LiteIslandCore/         # Pure value models, HookContext, Provider protocol, SessionHub, process lookup (~400 LOC)
│   ├── LiteIslandTransport/    # Unix socket server, NDJSON framing, recorder/replayer (~400 LOC)
│   ├── LiteIslandFocus/        # FocusRouter: NSWorkspace, AXUIElement, osascript (~250 LOC)
│   ├── LiteIslandProviders/    # Autonomous providers (each with its own FSM, events, installer, and tailer) on shared, agent-neutral mechanics
│   │   ├── Claude/
│   │   ├── Codex/
│   │   ├── Antigravity/
│   │   └── Pi/
│   ├── LiteIslandChrome/       # NSPanel notch shell, geometry, multi-display, top-edge push (~600 LOC)
│   ├── LiteIslandUI/           # Pure SwiftUI views: Notch views, Onboarding, Preview fixtures (~800 LOC)
│   ├── LiteIsland/             # App entry point, MenuBarExtra, setup window & System Settings guide, wiring (~500 LOC)
│   └── LiteIslandBridge/       # Ultra-thin CLI bridge executable (~250 LOC)
├── Fixtures/                   # demo.jsonl: display-only sessions for `LiteIsland --replay`
└── Tests/
    ├── LiteIslandCoreTests/
    ├── LiteIslandTransportTests/ # Framing, socket server, capture/replay, real bridge binary
    ├── LiteIslandFocusTests/     # Command construction, routing order, fallbacks
    ├── LiteIslandChromeTests/    # Geometry, icon avoidance, edge push, collapse timing
    ├── LiteIslandUITests/        # Markdown, view model, PNG snapshots
    ├── LiteIslandTests/          # Hook-to-island pipeline, fixture replay, System Settings guide
    └── LiteIslandProvidersTests/ # Pure deterministic event-sequence tests per agent
```

---

## 5. Testing Strategy

* **Swift Testing (`import Testing`)** across all unit tests.
* **Add a test only for** recorded agent behavior, a fixed bug, a risk to user data, or a security boundary. Test shared logic once.
* **Provider FSM Tests**: Feed recorded `.jsonl` event sequences into each provider's pure reducer/actor and assert exact `[SessionCard]` transitions (no running agents or real filesystem needed).
* **Transport & Focus Unit Tests**: Verify framing, truncation/oversized payload protection, drift detection, and `argv`-based `osascript` argument construction without executing real scripts.
* **UI Previews & Replay Harness**: Every view in `LiteIslandUI` must render cleanly in SwiftUI `#Preview` using static `SessionCard` fixtures, decoupled completely from `NSPanel` and live sockets.
* **Visual Snapshots**: `LITEISLAND_SNAPSHOT_DIR=<folder> swift test --filter VisualSnapshotTests` renders every fixture to PNG, both as plain views and inside the real (hidden) panel. It needs no Screen Recording permission.
* **End-to-End Verification Gate (`./scripts/verify.sh` & `verify` skill)**: Every non-trivial change runs through `./scripts/verify.sh` (build, Swift Testing suite, adversarial `liteisland-bridge` latency/payload tests under `< 50 ms`, and automated architecture/security boundary checks), plus visual snapshot inspection for UI changes.

## 6. Lightweight Engineering Budgets (No Heavy Telemetry)

Rather than building a monitoring stack or benchmark suite, LiteIsland enforces four simple pass/fail budgets:

| Budget | Target | Why |
| :--- | :--- | :--- |
| **`liteisland-bridge` latency** | `< 50 ms`, always exits `0` | Hook execution must never stall or break an agent turn. |
| **Idle CPU / Memory** | `~0%` idle CPU, `< 100 MB` RSS | Event-driven + `kqueue` liveness; proves no hidden polling loops. An empty AppKit + SwiftUI app already takes about 70 MB, mostly shared system frameworks; the island peaks at about 80 MB. |
| **File & Core Discipline** | `SessionHub` stays a pure aggregator; review responsibilities if a file passes `~600–800 LOC` | Prevents another 6,900-line `AppState` monolith without forcing artificial micro-files. |
| **Boundary Hygiene** | `0` agent branches in `Core`/`Chrome`/`UI`; `0` forbidden TCC APIs | Enforced automatically in `./scripts/verify.sh`. |
