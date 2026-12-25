# Design Specification — LiteIsland

## 1. Visual Philosophy

LiteIsland follows **macOS 26+ Human Interface Guidelines (HIG)** with zero custom skinning gimmicks:

* **Native Materials First:** Embrace **Liquid Glass** (`glassEffect`, `GlassEffectContainer`) on floating surfaces (Onboarding / Setup panel, controls) and true **Dark Aqua** seamlessly merging into the physical hardware notch for the island shell itself.
* **Semantic Hierarchy:** Use Apple semantic foregrounds (`.primary`, `.secondary`, `.tertiary`) and system fills instead of hardcoded `Color.white.opacity(...)` magic values.
* **Strict Concentric Geometry:** Every nested container obeys `innerRadius = outerRadius - padding` (using macOS 26 `ConcentricRectangle` where appropriate, or explicit geometric constants such as `22 pt` outer shell, `8 pt` inset, `14 pt` row highlight).
* **Chromatic Restraint:** Default to calm, neutral monochrome states. Reserve color strictly for high-signal states (e.g., error/attention edge accent or permission ready checkmark) so the notch never competes with the user's editor.
* **macOS 27 Polish:** Where running on macOS 27+, respect `@Environment(\.appearsActive)` on standard floating windows (like Setup & Status) so inactive windows dim naturally.

---

## 2. Notch Shell (`LiteIslandChrome`) & Island Content (`LiteIslandUI`)

### Chrome / UI Decoupling
`NotchChrome` is an isolated AppKit shell (`NSPanel`) responsible solely for:
* Physical notch detection & multi-display geometry (and graceful fallback on non-notch displays).
* Space & fullscreen presentation (`collectionBehavior`, window level, menu bar icon avoidance).
* Zen-style top-edge push gesture to expand and smooth spring collapse back into the notch.
* Taking key focus before forwarding a click so **one click** reliably jumps without requiring a first "activate window" click.

`NotchChrome` accepts two pure SwiftUI view builders (`collapsedContent` and `expandedContent`). It has **zero knowledge** of sessions, agents, or providers—meaning all UI work can be iterated inside Xcode Previews or a normal debug window.

### Collapsed State (Idle & Active)
* **No active sessions:** Completely hidden (or minimal top-edge presence only on push).
* **Active sessions:** Compact monochrome indicator flanking the notch (subtle activity pulse for `.thinking` + crisp `.primary` active count).

### Expanded State (Inset Session List)
* **Flat Inset List:** No nested card-inside-card boxes, no dashed dividers, no heavy borders.
* **One Exchange Per Card:**
  * Header line: Agent icon/badge + project/workspace name + model label (muted) + phase chip (solid high-contrast chip when active; borderless muted chip when resting).
  * Body: Compact single-line user prompt + compact Markdown reply summary (plain-text links so clicks always route to `FocusRouter`).
  * Resting rows render in `.secondary` hierarchy (including muted Markdown code blocks/tables) and brighten smoothly to `.primary` on hover.

---

## 3. First-Run Onboarding & Setup Guide (Skydive-Inspired)

Inspired by OpenAI **Skydive** on macOS, LiteIsland replaces a traditional multi-tab Settings window with a **focused, translucent, 3-step Liquid Glass walkthrough** on first launch (re-openable anytime from the menu bar as **Setup & Status**).

### Visual Principles
* Frameless/minimal-chrome centered floating window using Liquid Glass / native vibrancy, generous whitespace, crisp SF Pro typography, and fluid step transitions.
* **Zero prompt-bombing:** Never trigger macOS system permission dialogs automatically on app launch. Always explain *why* in one plain sentence before opening System Settings.
* **Live Reactivity:** Background-poll permission state (`AXIsProcessTrusted()`) while Step 2 is visible—the moment the user flips the toggle in System Settings, the UI turns green (`✓`) and advances smoothly without a "Refresh" button.

### The 3 Steps

1. **Step 1 — Welcome**
   * Miniature interactive notch graphic illustrating collapsed → expanded motion.
   * One-line summary: *"Monitor Claude, Codex, Antigravity, and Pi from your notch—click any card to jump straight back."*
   * Primary action: **Get Started**.

2. **Step 2 — System Permission (Accessibility)**
   * Single clean card explaining why **Accessibility** is needed (*"Lets LiteIsland focus the exact terminal tab or app window when you click a card."*).
   * Subtle miniature toggle visual + **Open Accessibility Settings** button (deep-links to `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`).
   * Quiet footnote noting that macOS may ask once for **Automation** permission the first time you jump to a terminal app (like Ghostty or Terminal)—and explicitly reassuring the user that **Screen Recording is never requested**.
   * Auto-advances once granted (with a subtle "Skip for now" escape hatch).

3. **Step 3 — Connect Your 4 Agents & Try It Live**
   * Auto-detects installed tools on disk and renders 4 clean inset rows:
     * **Claude** (CLI & Desktop Code)
     * **Codex** (CLI & Desktop)
     * **Antigravity**
     * **Pi**
   * Each row shows live status (`Not Detected` / `Ready to Connect` / `Connected`), a one-click **Connect / Disconnect** control, and a disclosure indicator showing the exact config/plugin path LiteIsland touches.
   * Footer includes a **Send Test Card** button that pushes a realistic mock card into the real notch immediately, letting the user push the top edge and verify the feel before clicking **Done**.

---

## 4. Menu Bar Surface

After onboarding, LiteIsland lives quietly as a monochrome template menu bar icon with a minimal native menu:
* Active session summary (disabled header line)
* **Setup & Status…** (reopens the Setup panel)
* **Launch at Login** (toggle via `SMAppService.mainApp`)
* **Diagnostics** submenu (Schema drift status, Capture 30s Live Events, Replay Fixture…)
* **Quit LiteIsland**
