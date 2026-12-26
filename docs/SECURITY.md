# Security & Threat Model — LiteIsland

This document defines what LiteIsland actually protects against—and just as importantly, what is **out of scope**—so contributors and AI coding agents make proportionate, practical security decisions without inventing unnecessary friction or overlooking real hazards.

---

## 1. Operational Context

* **Deployment model:** Single-user, local-only macOS desktop utility running strictly under the current user's UID.
* **Network surface:** **Zero.** LiteIsland opens no TCP/UDP listeners and makes no outbound network requests.
* **Privilege level:** Standard unprivileged user process. Never requests root, `sudo`, or privileged helper daemons (`SMJobBless`).
* **Execution boundary:** Display-only + window focus routing. LiteIsland never executes agent tool calls, never approves permissions on the user's behalf, and never opens arbitrary URLs from transcript content. The only URLs it opens are fixed-scheme deep links that a provider builds from a validated session ID.

---

## 2. Assets & Real Threats (What We DO Care About)

### Asset A — User's Agent Configurations (`~/.claude/`, `~/.codex/`, `~/.gemini/config/`, `~/.pi/`)
* **Threat:** A buggy installer corrupting or truncating the user's existing JSON/TOML settings.
* **Mitigation:**
  * Prefer self-contained plugin/extension directories (`pi-liteisland/`, Claude plugin directory) over mutating shared user settings files.
  * When editing a shared config file is unavoidable, use **atomic write-to-temp + rename**, preserve unknown keys/comments where possible, make installs strictly **idempotent**, and provide a clean **Uninstall** that removes only LiteIsland's entries.

### Asset B — Agent Execution Reliability (Availability / DoS of User Workflow)
* **Threat:** A hung socket, dead server, or slow bridge process freezing Claude/Codex/Antigravity hooks.
* **Mitigation:**
  * `liteisland-bridge` is strictly fire-and-forget with hard timeouts (`<= 50 ms` connect/write), bounded payload size (e.g., max `256 KB` per message), and **always exits `0`** on IPC failure.

### Asset C — Local Command / AppleScript Injection via Untrusted Session Data
* **Threat:** A repository path, branch name, terminal title, or prompt snippet containing quotes, backslashes, or shell metacharacters gets interpolated into AppleScript or shell commands when jumping to a window/tab.
* **Mitigation:**
  * **Never** invoke `/bin/sh -c` with interpolated dynamic strings. Use `Process` with explicit `executableURL` and `arguments` arrays.
  * **Never** interpolate dynamic values (paths, window hints, tab IDs) into AppleScript source strings. Always pass dynamic values through `osascript` arguments:
    ```swift
    // Good: fixed script + argv
    // osascript -e 'on run argv ... end run' -- <untrustedValue>
    ```
  * `Command.appleScript` takes its source as a `StaticString`, so interpolation does not compile. It is the only place that runs AppleScript.
  * Deep links combine a compile-time prefix with an ID limited to letters, digits, `-`, and `_`, and are only ever opened in the target app itself.
  * Run `osascript` out-of-process with a strict timeout (e.g., `<= 5 s`) off the main thread.

### Asset D — Local IPC Boundary & Transcript Privacy
* **Threat:** Placing sockets in world-writable `/tmp` invites symlink races or multi-user collisions; leaking prompt/reply contents into system logs (`os_log` / Console) persists sensitive code/secrets on disk.
* **Mitigation:**
  * Place the Unix domain socket inside a user-private `0700` directory:
    `~/Library/Application Support/LiteIsland/run/ipc.sock` (socket mode `0600`).
  * Keep conversation prompts/replies in memory only. Never log prompt/reply text to `Logger` (mark any diagnostic identifiers `.private` or omit body text).
  * When the user explicitly clicks **Capture 30s Live Events**, write only to a clearly surfaced local diagnostics path and redact/strip freeform prompt bodies unless the user explicitly opts into full payload capture.
  * `liteisland-bridge` forwards only environment variables named by `--capture-env`. Installers may name session identifiers and project paths, never tokens or credentials.
  * Enforce bounded message framing (max line size `256 KB`) on the socket server so malformed input cannot exhaust memory.

### Asset E — macOS Privacy Permissions (Least Privilege TCC)
* **Allowed permissions:**
  * **Accessibility (`AXIsProcessTrusted`)**, called *System & App Protection Override* since macOS 27.3 — picks a desktop window by its title. Optional, and marked so in the setup window; no agent needs it yet. Since 27.3 the check has to name all applications, because access to a single one counts as trusted as well.
  * **Automation (`com.apple.security.automation.apple-events`)** — instructs terminal apps (currently Ghostty) to select a tab. Optional; requested from the setup window or on the first jump.
* **Strictly Forbidden permissions:**
  * **No Screen Recording** (never call APIs that trigger Screen Recording prompts, such as reading other apps' window names via `CGWindowListCopyWindowInfo`). The setup guide reads only the positions and sizes of System Settings windows, which need no permission.
  * **No Full Disk Access**, **No Microphone**, **No Camera**, **No Contacts/Location**, **No Root elevation**.
* **Signing hygiene:** Sign installed builds with a stable identity, so macOS permissions persist across rebuilds instead of requiring repeated re-authorization. `scripts/create-signing-identity.sh` creates a self-signed one in the login keychain. Its key is not exportable, and the certificate is never trusted system-wide, because `codesign` does not need that. `scripts/build-app.sh` prefers it, then an Apple Development certificate, and otherwise signs ad hoc with a warning. The certificate never leaves the Mac, so GitHub Actions builds are signed ad hoc.

---

## 3. Explicit Non-Threats (Do NOT Over-Engineer For These)

To keep the codebase lean and avoid paranoia-driven complexity:

* **Compromised local user account / root attacker:** Out of scope. Any process running as the user's UID already has direct access to the user's terminals, source code, and agent configs. Do not add cryptographic MACs, OAuth tokens, or TLS on top of the `0700`-protected local Unix domain socket.
* **Remote network attackers:** Out of scope. LiteIsland does not listen on any network interface and does not make network calls.
* **Prompt injection inside rendered Markdown:** LiteIsland is strictly display-only. Markdown links are rendered as plain non-clickable text (clicks route only to `FocusRouter`), no HTML/JS WebView is used, and no commands are derived from assistant text. Standard SwiftUI `Text` / `AttributedString` rendering is sufficient.
* **Multi-user / Enterprise MDM / Sandboxed App Store distribution:** Out of scope. LiteIsland is a personal, non-sandboxed direct-run macOS app (App Sandbox would break reading `~/.claude`, `~/.codex`, `~/.pi` and invoking hooks).

---

## 4. Security Review Checklist for PRs / Agent Edits

1. Does any new code introduce a network listener or outbound HTTP call? → **Reject.**
2. Does any new code trigger a Screen Recording or Full Disk Access prompt? → **Reject.**
3. Are all `Process` and `osascript` calls free of string interpolation into scripts/shells? → **Required.**
4. Does `liteisland-bridge` still exit `0` within `< 50 ms` if the app is closed or hung? → **Required.**
5. Are all config installer edits idempotent, atomic, and cleanly reversible? → **Required.**
