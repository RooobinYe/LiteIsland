# Product Specification — LiteIsland

## 1. Mission

**LiteIsland** is a personal, ultra-clean macOS notch companion for developers running multiple local AI coding agents in parallel.

It does exactly two things well:

1. **Ambient Visibility** — Shows what your active AI agents are doing right now (thinking, waiting, or finished) directly from the MacBook notch, displaying **one exchange per card** (last prompt + latest reply summary). When a session finishes, the island opens for a moment to show its reply.
2. **One-Click Return** — Clicking any card immediately brings focus to the exact desktop window or terminal tab (e.g., Ghostty tab, Codex Desktop thread, Antigravity window, Claude Desktop window).

---

## 2. Supported Agents (Deep Support Only)

LiteIsland deliberately supports **only 4 agent ecosystems**, each treated as a first-class citizen with dedicated lifecycle logic and tests:

| Agent | Surfaces Covered | Signal Source |
| :--- | :--- | :--- |
| **Claude** | Claude Code CLI + Claude Desktop (**Code tab only**) | Official Claude hooks (installed as a plugin, not mutating global `settings.json`) + read-only tail window |
| **Codex** | Codex CLI + Codex Desktop | Official Codex hooks (hooks own lifecycle; zero discovery polling) + read-only tail window |
| **Antigravity** | Antigravity IDE + `agy` CLI | Official Antigravity hooks (installed as a plugin) + read-only tail window + app bundle activation |
| **Pi** | Pi Coding Agent | Native `pi-liteisland/` TypeScript extension over local Unix socket |

### Per-Agent Behavioral Contracts (Hard-Won Edge Cases)

Every provider must enforce these exact invariants:

* **All providers**
  * Show `.waiting` only if the agent says explicitly that it waits for the user, and keep the session `.thinking` otherwise. Never infer it, even if an approval is missed.
  * Show `.stopped` only if the agent says explicitly that the user interrupted the turn. A turn that merely fell silent is `.done`.
  * Show the session title only as the agent tells it.

* **Claude (`ClaudeProvider`)**
  * Explicit are `PermissionRequest`, which Claude Code fires when it is about to ask the user, and `Elicitation`.
  * Install hooks as an isolated plugin bundle rather than editing `~/.claude/settings.json` directly.
  * Treat both CLI and Claude Desktop Code tab uniformly via the hook stream.
  * Ignore reopened historical sessions that emit startup hooks without new user/turn activity. A card appears with the first prompt, because Claude Desktop also starts sessions ahead of time.
  * Never show text that Claude Code or Claude Desktop added as the user's prompt, such as the report of a finished background task.
  * Keep the session `.thinking` on `Stop` while a background subagent or workflow is still running, but not for a background shell, which may be a server that never ends.
  * Preserve `.thinking` across silent reasoning turns so they never prematurely flip to `.done`.
  * Do not flip an idle session to `.thinking` during background context compaction.
  * Preserve the active model label across new and restarted sessions.
  * **Out of scope:** Claude Desktop Chat and Cowork (no official hooks). Revisit only if official hooks ship.

* **Codex (`CodexProvider`)**
  * Hooks strictly own session creation and lifecycle for both CLI and Desktop; never run background discovery polling that competes with hooks.
  * Enforce one card per Codex Desktop conversation.
  * Explicit are only questions. An approval is not, because Codex does not tell whether the user or a model decides on it.
  * Filter out internal auto-review (`guardian`) threads so they never appear as user sessions.
  * Do not write deprecated `features.hooks` keys into `config.toml`.
  * Route clicks to the exact Ghostty/terminal tab (CLI) or Codex Desktop thread/window.

* **Antigravity (`AntigravityProvider`)**
  * Nothing is explicit, so a card is never `.waiting`.
  * Do **not** register a `PreToolUse` hook (and clean up any legacy entries if migrating).
  * Preserve `.thinking` across long reasoning stretches and turn transitions.
  * Keep the session `.thinking` on `Stop` while background tasks/subagents are still running.
  * Register and activate the Antigravity app bundle cleanly on click.

* **Pi (`PiProvider`)**
  * Explicit are the dialogs that Pi reports while the agent works, not those that the user opens.
  * Install as a self-contained directory `~/.pi/agent/extensions/pi-liteisland/index.ts`.
  * Forward structured lifecycle events including the active model ID directly over LiteIsland's local socket.
  * Never slow down, block, or break Pi: the extension only listens, and drops what it cannot deliver.
  * Keep the session `.thinking` across automatic retries and compaction, until Pi will not go on by itself.
  * Leave out subagents, whether they run as processes or within the main session's process.

---

## 3. Explicit Non-Goals

To prevent LiteIsland from ever regressing into a bloated multi-ten-thousand-line monolith, the following are **explicitly out of scope**:

* No shallow integrations for 15+ other editors/agents (Cursor, Windsurf, Cline, Roo, Qoder, Trae, Grok, MiMo, etc.).
* No Claude Desktop Chat / Cowork filesystem scraping.
* No interactive tool-approval / permission-request modals inside the notch (display-only; approve in the agent itself).
* No global keyboard shortcuts or floating completion toast popups.
* No push notifications, usage quotas, plan limits, session recaps, follow-up reminders, or remote SSH installers.
* No exact tab selection beyond terminals that expose a tab's TTY for scripting (currently Ghostty), and no tmux pane switching. A click still activates any other terminal.
* No multi-language localization (`L10n`) — clean English (or single chosen UI language) only.
* No heavy multi-tab Settings window — replaced by a lightweight Onboarding / Setup & Status panel + menu bar menu.

---

## 4. Core User Experience

1. **Idle / Collapsed Notch**: A whisper-quiet count while there are sessions, muted while all of them rest, and nothing at all without any. It is monochrome unless a session waits for the user, which turns the active count yellow. A session that has rested for 30 minutes is removed. It is shown on the built-in display with the notch only.
2. **Zen-Style Expansion**: Push cursor firmly into the top screen edge above the notch to expand smoothly; moving away closes straight back into the notch.
3. **One-Click Jump**: Clicking a card takes key focus before routing so **a single click** always jumps directly to the target window/tab. Links inside Markdown replies render as plain text so clicking anywhere on a card triggers the jump rather than opening a browser.
4. **First-Run Setup (Skydive-Inspired)**: Minimal 3-step Liquid Glass walkthrough (Welcome → Automation and, optionally, System & App Protection Override, guided through System Settings with live auto-advance → 4-Agent one-click connect + "Send Test Card" verification). Accessible anytime later from the menu bar as the Setup & Status panel.
5. **Diagnostics & Drift Recovery**: Menu bar exposes:
   * Any detected **schema drift** warnings (unknown hook events/fields from updated agents).
   * One-click **"Capture 30s Live Events"** to record a fresh `.jsonl` fixture whenever an upstream agent changes its payload format.
