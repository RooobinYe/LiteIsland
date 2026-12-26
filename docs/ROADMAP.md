# Implementation Roadmap — LiteIsland

This roadmap is structured as **vertical, independently verifiable milestones** designed for incremental AI-assisted or human implementation.

## How to Execute a Milestone

1. Read `docs/PRODUCT.md`, `docs/ARCHITECTURE.md`, `docs/DESIGN.md`, and `docs/SECURITY.md` before starting.
2. Work on **one milestone (or one sub-milestone under M5) at a time**. Do not pull forward later milestones or add out-of-scope features.
3. End every milestone by running `./scripts/verify.sh` and checking every item under **Done When**.
4. Keep commits focused per milestone so any step can be reviewed or reverted cleanly.

---

## M1 — Local IPC Transport, Real Bridge & Replay Harness

**Goal:** Establish the real fire-and-forget wire path from external hooks to LiteIsland, plus the 30s live capture and fixture replay pipeline.

**Modules:** `LiteIslandTransport` (new target), `LiteIslandBridge`

**Scope:**
- Create `LiteIslandTransport` target:
  - Unix domain socket server at `~/Library/Application Support/LiteIsland/run/ipc.sock` (create parent dir with `0700`, socket with `0600`, clean up stale socket on startup).
  - Bounded NDJSON framing (`<= 256 KB` per line; reject/drop oversized or malformed lines without crashing).
  - Dispatch decoded `RawHookEnvelope` values to registered providers by `agent`.
  - Built-in **30-second live capture ring** (sanitized/redacted option) exporting `.jsonl` fixtures, and a **Replay** runner that feeds `.jsonl` fixtures into providers.
- Upgrade `Sources/LiteIslandBridge/main.swift`:
  - Send `RawHookEnvelope` as single-line NDJSON over POSIX Unix socket with strict non-blocking timeout (`<= 50 ms`).
  - Capture `TERM_PROGRAM`, `TMUX_PANE`, Ghostty variables, TTY, cwd, host app, the host agent PID (first non-shell ancestor), and `--capture-env` variables into `HookContext`.
  - Exit `0` silently on missing socket, timeout, or any I/O failure.

**Done When:**
- Integration test launches the socket server on a temporary path, executes the built `liteisland-bridge` binary, and asserts exact `RawHookEnvelope` delivery.
- `./scripts/verify.sh` passes all adversarial bridge cases (missing socket, empty stdin, malformed JSON, 512 KB payload) with `exit 0` and `< 50 ms` latency.
- Replay test feeds a multi-line `.jsonl` fixture and verifies ordered dispatch.

---

## M2 — Notch Chrome, Native Island UI & Visual Snapshot Verification

**Goal:** Build the decoupled macOS 26+ notch window shell and pure SwiftUI island views—completely driven by mock/replay fixtures before wiring any real agent.

**Modules:** `LiteIslandChrome` (new target), `LiteIslandUI` (new target), `LiteIsland`

**Scope:**
- Create `LiteIslandChrome`:
  - `NotchPanelController` (`NSPanel` hugging physical notch geometry; graceful top-center fallback on non-notch displays; multi-display & fullscreen Space support; menu bar icon avoidance).
  - Zen-style top-edge push gesture to expand and smooth spring collapse straight back into the notch.
  - Take key focus on click before routing so one click always works.
  - Strictly decoupled: accepts `collapsedContent` and `expandedContent` SwiftUI closures with zero knowledge of `SessionCard` or agents.
- Create `LiteIslandUI`:
  - `IslandViewModel` (`@MainActor @Observable`) consuming `SessionHub.stream()`.
  - `CollapsedNotchView`: active and total count, monochrome unless a session waits, only a muted total while every session rests, and invisible without sessions.
  - `ExpandedSessionListView` & `SessionRowView`: Dark Aqua, white and semantic muted colors, concentric corners (`22 pt` outer / `8 pt` inset / `14 pt` row), flat inset rows, one exchange per card, hover-brightened resting rows, plain-text Markdown reply summary (links non-clickable).
  - SwiftUI `#Preview` fixtures covering idle, single thinking, multi-agent mixed, long Markdown, and error states.
- Add an offscreen visual snapshot command/test (using `ImageRenderer`) that exports PNGs of collapsed, expanded, and hover/resting states to a temp folder so the `verify` skill can visually inspect UI changes.

**Done When:**
- App launches, displays replay fixture cards in the notch, expands smoothly on top-edge push, and collapses back cleanly.
- Rendered PNG snapshots pass visual inspection (no clipped text, balanced padding, strict concentric corners, readable Dark Aqua contrast).
- `./scripts/verify.sh` passes and confirms zero agent-specific branching in `Chrome`/`UI`.

---

## M3 — Deterministic Focus Router (`LiteIslandFocus`)

**Goal:** Clicking any session card reliably brings the exact desktop window or terminal tab to the foreground in one click.

**Modules:** `LiteIslandFocus` (new target)

**Scope:**
- Implement `FocusRouter`:
  - `.desktopApp(bundleIdentifier, windowHint)`: activate via `NSWorkspace` and refine window selection via `AXUIElement` when `windowHint` is present (never triggering Screen Recording).
  - Exact desktop conversations: extend the desktop target with a provider-built deep link (validated ID, fixed scheme), falling back to plain activation.
  - `.terminal(bundleIdentifier, tty)`: select the tab/split by TTY where the terminal supports it (currently Ghostty), and only activate any other terminal.
  - Out-of-process `/usr/bin/osascript` runner off the main thread with `<= 5 s` timeout and **strict `argv` parameter passing** (`on run argv ...`), zero string interpolation into AppleScript or `/bin/sh`.
- Wire card clicks in `LiteIsland` to `FocusRouter`.

**Done When:**
- Unit tests verify `osascript` command construction with adversarial inputs (spaces, single/double quotes, backslashes, newlines).
- Manual live verification: clicking a test card jumps straight to a specific Ghostty tab and to a desktop app window on the first click.
- `./scripts/verify.sh` passes with zero forbidden shell/TCC patterns.

---

## M4 — Skydive-Inspired Onboarding, Setup & Menu Bar

**Goal:** Deliver a refined macOS 26+ Liquid Glass first-run walkthrough that replaces any bloated settings window.

**Modules:** `LiteIslandUI`, `LiteIsland`

**Scope:**
- Build the 3-step frameless **Onboarding / Setup & Status** floating window (`docs/DESIGN.md` §3):
  - **Step 1 — Welcome:** Miniature notch + concise value proposition + **Get Started**.
  - **Step 2 — Permissions:** One card each for **Automation** and **System & App Protection Override** (called Accessibility before macOS 27.0, and Device Control and Data Access before 27.3). Both are completed in System Settings, with a guide attached to its window that follows the user's steps. Live detection marks a card as done and advances once both are granted. Neither is required, so the step can be skipped.
  - **Step 3 — Connect 4 Agents & Try Live:** 4 inset rows (`Claude`, `Codex`, `Antigravity`, `Pi`) rendering an agent-neutral connection state (status, Connect/Disconnect control, path), plus a **Send Test Card** button that puts a card into the notch immediately; clicking the card returns to setup. Detection and installation are provider-owned and arrive in M5: until an agent's provider exists, its live row is shown as unavailable, and the other states are covered by fixtures.
- Implement the `MenuBarExtra` menu: **Setup & Status…**, **Launch at Login** (`SMAppService.mainApp`), **Capture 30s of Live Events**, **Quit**.

**Done When:**
- First launch presents the onboarding flow cleanly; granting both permissions auto-advances without manual refresh.
- Clicking **Send Test Card** triggers the live notch card; visual snapshots of all 3 steps, including every Step 3 row state, look crisp in Dark/Light contexts.
- `./scripts/verify.sh` passes.

---

## M5 — Deep Agent Providers (`LiteIslandProviders`)

Implement **one provider per focused session/PR**. Every provider lives in its own isolated folder (`Sources/LiteIslandProviders/<Agent>/`) containing its own `actor` FSM, idempotent/atomic `Installer` + `Uninstaller`, optional read-only tail-window reader, `kqueue` PID exit watcher (where applicable), `SchemaDriftEvent` detector, and deterministic `.jsonl` fixture unit tests.

Each sub-milestone also makes its agent's row in onboarding Step 3 live: on-disk detection, one-click Connect/Disconnect backed by the provider's installer, and the exact path it touches.

The first sub-milestone also adds a **Schema Drift** item to the menu, fed by `SessionProvider.driftEvents()`.

The **Known inputs** below were learned from `CodeIsland` and from inspecting live processes. Confirm them against fixtures recorded with the M1 capture before relying on them.

### M5.1 — `AntigravityProvider`
- Confirmed inputs (Antigravity 2.43.1; fixtures recorded from its engine with a mock model):
  - Antigravity loads `~/.gemini/config/plugins/<name>/` as a plugin by itself, with the next message even in open conversations, and runs its hooks inside that folder. The shared `~/.gemini/config/hooks.json` stays untouched. `PreInvocation` and `Stop` take a plain list of handlers; any other shape is ignored silently.
  - The payload has `conversationId`, `lastUserInput`, `modelName`, `cwd`, and `workspacePaths`, but no reply. The transcript already has it when `Stop` fires. `lastUserInput` is empty for an image alone, and a turn that Antigravity starts by itself repeats the input before it.
  - `Stop` carries `fullyIdle: false` while a command, timer, or subagent runs in the background, whose end wakes the agent up again. A subagent is a conversation of its own whose `rootConversationId` names the visible one.
  - No hook fires while Antigravity waits for an approval or an answer, so a card is never `.waiting`. None fires for an interrupted turn either, although the documentation promises `USER_CANCELED`: its card stays `.thinking` until the next prompt or the silence limit.
  - No source of a conversation's title is known, so none is shown.
  - One `language_server` runs all conversations. After a restart, it resumes unfinished turns by itself. No link opens an existing conversation, so a click only activates the app.
- Hook installer (explicitly **omitting `PreToolUse`**, cleaning legacy entries if any) + clean uninstaller.
- Preserve `.thinking` across long reasoning stretches and turn transitions.
- Keep `.thinking` on `Stop` while background tasks/subagents remain active.
- Populate `.desktopApp` focus target for Antigravity app bundle activation.
- Fixture tests covering normal turn, long reasoning, Stop-with-background-tasks, and unknown/drifted events.

### M5.2 — `CodexProvider`
- Confirmed inputs (Codex CLI 0.177.4 and Codex Desktop's engine 0.180.0-alpha.5.1; fixtures recorded from both):
  - Codex runs new hooks only after the user reviews them, in `/hooks` or in Codex Desktop's settings, so Connect says so. It remembers the review by the hook's position in `~/.codex/hooks.json` and its exact definition. LiteIsland's hooks therefore go last, keep their place, and call the bridge at a fixed path, so that updates need no new review.
  - `Interrupt` and `SessionEnd` hook timeouts are capped at 3 s.
  - Opening or resuming a conversation fires nothing before the first prompt, and a resumed one keeps its `session_id`.
  - A failed turn has no `Stop`, only a `PostModelRequest` with `status: "failed"` for each attempt. The card shows the error once Codex has not tried again for 10 s.
  - No hook says that the user is asked for an approval. `PermissionRequest` fires before Codex decides whether the user or a model is asked, and does not tell which. LiteIsland does not guess: it leaves the hook out, and the card stays `.thinking`.
  - Only a question through `request_user_input` shows `.waiting`. Nothing fires for the answer, so the next `PreModelRequest` ends it. Subagents cannot use that tool, so none of their events changes a card.
  - `guardian` threads run no hooks. `/review` does, in a thread of its own that never reports its end, so it shows no activity.
  - The CLI runs the sessions of all terminals in one background server, whose hooks do not name the terminal. The provider takes the one that received a keystroke around the time of the prompt, and prefers the known one if there are several. The server completes a turn even if its terminal is closed.
  - `~/.codex/session_index.jsonl` tells the names of conversations, with a new line for every change. Not every conversation has one.
  - Refusing an approval counts as an interruption and fires `Interrupt`.
  - Only the default `~/.codex` is supported, not another `CODEX_HOME`.
- Known input, still to be tried live: `codex://threads/<session_id>` opens the exact Desktop thread, so no extra variable is needed.
- Pure hook ownership for both Codex CLI and Codex Desktop (**zero discovery polling**).
- Enforce one card per Codex Desktop conversation; filter out `guardian` auto-review threads.
- Hook installer without writing deprecated `features.hooks` into `config.toml` + clean uninstaller.
- Read-only tail-window reader for latest exchange (`prompt` + `replySummary`) + `kqueue` PID liveness for CLI sessions.
- Focus routing to exact Ghostty/terminal tab (CLI) or Codex Desktop thread/window.
- Fixture tests covering CLI turn, Desktop resume/thread dedup, guardian filtering, PID exit cleanup, and schema drift.

### M5.3 — `ClaudeProvider`
- Confirmed inputs (Claude Code 2.1.358; fixtures recorded from Claude Desktop's engine):
  - Claude Code loads `~/.claude/skills/<name>/` as a plugin by itself. Open sessions only pick it up after `/reload-plugins`.
  - `Stop` carries `last_assistant_message` and `background_tasks`, and an interrupted turn fires `Interrupt` instead. Before 2.1.335 there is no `Interrupt` and no `model`; unknown hook names are ignored, so one installation serves every version. There, an interrupted turn stays `.thinking` until the next prompt or the silence limit.
  - The transcript tells the title of a conversation, in `custom-title` entries if the user or Claude Desktop named it, and otherwise in `ai-title` ones. Both are repeated now and then, so the tail window has them. Empty ones occur in between.
  - The output of a `! command` arrives as a prompt, and Claude answers it briefly. For a command that keeps running, Claude Desktop sends it only after 5 minutes. It is a turn like any other, and its card shows the command.
  - Approving a permission request fires no event. The card stays `.waiting` until the approved tool has finished.
  - According to the documentation, `PermissionRequest` fires when Claude Code is about to ask the user. It also fires for a call that is denied at once because nobody can be asked, as with `claude -p`, so such a card may show `.waiting` until that tool call ends.
  - Claude Desktop keeps idle sessions running for hours, but ends them under memory pressure. Their cards go with them and return with the next prompt.
- Known inputs: Claude Desktop runs the same engine and hooks as the CLI. Install hooks with `--capture-env CLAUDE_CODE_HOST_SESSION_ID`; `claude://code/continue?session=<that ID>` opens the exact Code-tab session, whereas the payload's `session_id` does not work there.
- Isolated plugin-based hook installer (never mutating global `~/.claude/settings.json` directly) + clean uninstaller.
- Covers both Claude Code CLI and Claude Desktop **Code tab** via the unified hook stream (no Chat/Cowork file scraping).
- Enforce all behavioral invariants: ignore reopened past sessions without new activity, preserve `.thinking` across silent turns, ignore background compaction on idle sessions, preserve model label across restarts.
- Read-only tail-window reader for exchange summary + `kqueue` PID liveness.
- Fixture tests covering every edge case above plus schema drift.

### M5.4 — `PiProvider`
- Confirmed inputs (Pi 1.11.0; fixtures recorded from it with a local mock model):
  - The extension runs inside the Pi process and bypasses the bridge, so it fills in `context` itself: `process.pid`, `process.cwd()`, terminal variables from `process.env`, and the TTY looked up once with the first event.
  - `agent_end` also fires before every automatic retry and before compaction. Only `agent_settled` means that Pi will not go on by itself.
  - Escape during the countdown to a retry is reported as `aborted: false`. The extension recognizes it by the failed attempt that Pi has already set aside for the retry.
  - Permission requests and questions come from other extensions, whose dialogs fire `ui_prompt_start` and `ui_prompt_end`. Pi itself never asks. While the agent waits for the answer, it reports nothing else, not even with parallel tools or queued messages. Only an extension that does not wait for its own dialog lets it go on.
  - `pi.getSessionName()` goes along with every event, and `session_info_changed` reports a change in between.
  - `/new`, `/resume`, `/fork`, and `/clone` end the session with `session_shutdown` and load the extension anew for the next one. `/reload` does the same, but keeps the session. It is also how open sessions pick up the extension.
  - Subagents run as further processes or as sessions within the same process. The extension marks its process through an environment variable, and stays silent in whatever inherits the mark, unless it has a terminal interface of its own.
  - A main session that waits for background subagents counts as settled. Its card rests until their result starts the next turn.
- The extension is a string in the source, so it needs no resource bundle. Its tests run it in Node, and are skipped without it. `LITEISLAND_SOCKET` makes it use another socket.
- Self-contained extension installer writing `~/.pi/agent/extensions/pi-liteisland/index.ts` (and clean uninstaller removing the folder).
- Direct structured lifecycle events + model ID over `ipc.sock`.
- Fixture tests covering turn lifecycle, model updates, terminal jump routing, and schema drift.

**Done When (for each sub-milestone):**
- Connect and Disconnect work from **Setup & Status**: connecting twice changes nothing further, and disconnecting removes only LiteIsland's entries.
- Unit tests pass against recorded/synthetic `.jsonl` fixtures for all listed edge cases.
- Live end-to-end run with the real agent updates the notch accurately, jumps back on click, cleans up cleanly when the session/process exits, and triggers zero drift warnings.
- `./scripts/verify.sh` passes.

---

## M6 — Packaging, Stable Code Signing & Daily Cutover

**Goal:** Package `LiteIsland.app` cleanly for daily use with persistent TCC permissions and verify steady-state resource budgets.

**Scope:**
- Build script (`scripts/build-app.sh` / `scripts/build-dmg.sh`) assembling `LiteIsland.app` (embedding `liteisland-bridge` under `Contents/Helpers/`, `Info.plist`, entitlements, and `AppIcon`).
- Stable local code signing support (Apple Development or fixed local certificate) so macOS Accessibility permissions persist across rebuilds.
- Optional GitHub Actions workflow (`workflow_dispatch`) for ARM64 macOS DMG builds.
- Steady-state verification during real daily use with all 4 agents:
  - Idle CPU `~0%` (confirming no hidden polling timers)
  - Resident memory `< 100 MB`
  - Zero zombie cards after killing/closing terminals and desktop apps

**Done When:**
- Signed `LiteIsland.app` runs daily alongside (then replaces) `CodeIsland`, passes all budgets in `docs/ARCHITECTURE.md`, and `./scripts/verify.sh` passes.
