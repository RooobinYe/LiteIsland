# Design Specification — LiteIsland

## 1. Visual Philosophy

LiteIsland follows **macOS 26+ Human Interface Guidelines (HIG)** with zero custom skinning gimmicks:

* **Native Materials First:** Embrace **Liquid Glass** (`glassEffect`, `GlassEffectContainer`) on floating surfaces (Onboarding / Setup panel, controls) and true **Dark Aqua** seamlessly merging into the physical hardware notch for the island shell itself.
* **Semantic Hierarchy:** Use Apple semantic foregrounds (`.primary`, `.secondary`, `.tertiary`) and system fills instead of hardcoded `Color.white.opacity(...)` magic values. Exception: prominent content on the black island is `Color.white`, because Dark Aqua's `.primary` is only about 85% white and looks gray there.
* **Strict Concentric Geometry:** Every nested container obeys `innerRadius = outerRadius - padding` (using macOS 26 `ConcentricRectangle` where appropriate, or explicit geometric constants such as `22 pt` outer shell, `8 pt` inset, `14 pt` row highlight).
* **Chromatic Restraint:** Default to calm, neutral monochrome states. Reserve color strictly for high-signal states (e.g., error/attention edge accent or the current step of a guide) so the notch never competes with the user's editor.
* **Inactive Windows:** Standard windows (like Setup & Status) sit on a system window material, which dims them naturally while inactive.

---

## 2. Notch Shell (`LiteIslandChrome`) & Island Content (`LiteIslandUI`)

### Chrome / UI Decoupling
`NotchChrome` is an isolated AppKit shell (`NSPanel`) responsible solely for:
* Physical notch detection. The island only exists on the display with the notch.
* Space & fullscreen presentation (`collectionBehavior`, window level).
* Zen-style top-edge push gesture to expand and smooth spring collapse back into the notch.
* Taking key focus before forwarding a click so **one click** reliably jumps without requiring a first "activate window" click.

`NotchChrome` accepts pure SwiftUI view builders (`collapsedContent`, `expandedContent`, `noticeContent`, and a `backdrop` behind the latter two). It has **zero knowledge** of sessions, agents, or providers—meaning all UI work can be iterated inside Xcode Previews or a normal debug window.

### Display & Menu Bar Icons
* The island stays on the built-in display with the notch. External displays never get one, so there is none while the lid is closed, nor on a Mac without a notch.
* The island opens the moment the pointer arrives at the top screen edge anywhere across the collapsed island's visible width, which is derived from the layout and never a fixed number. Crossing it on the way to the menu bar does nothing. It starts closing the moment the pointer leaves, without a grace period.
* Trigger and motion follow CodeIsland's `slim-fork`, except for its 150 ms closing delay, which felt sluggish: the shape opens with a slight bounce and closes without one, while the content fades in a beat behind it and out well ahead of it.
* The collapsed island extends to the left of the notch only. It covers menu bar icons there when the bar is full, because macOS does not let an app move the icons of others: their position is read-only, even with the Accessibility permission.

### Collapsed State (Idle & Active)
* **No sessions:** Completely hidden.
* **Only resting sessions:** Just their number, muted, so that it is clear that a push opens the list.
* **Active sessions:** Only the active and total session counts, as `2 / 4`, to the left of the notch: active in white, the rest muted. No activity dot or animation, since the white number already appears only while a session is active.
* **Waiting sessions:** The active count is yellow instead of white for as long as any session waits for the user. It is the only color beside the notch, and nothing else changes: no bell, dot, or animation.

### Expanded State (Inset Session List)
* **Order:** Sessions that wait for the user come first, then those that think, then the resting ones, each group by its latest change of phase or prompt.
* **Rows keep their places** while the list is open, so that none moves away from under the pointer. Ended sessions drop out, and new ones join at the end. The order is worked out again the next time the list opens.
* **Resting sessions** leave the list after 30 minutes and return with their next activity.
* **Flat Inset List:** No nested card-inside-card boxes, no dashed dividers, no heavy borders.
* **One Exchange Per Card:**
  * The agent's logo stands in a column of its own, in its official color, so that all text shares one left edge.
  * Header line: project name, session title, model, and phase with its age, as in `LiteIsland  Pick a layout  opus-5.6          Thinking · 4m`. All of it is plain text, and muted except for the project name and the phase. Whatever an agent does not tell is left out. So is how hard the model thinks, because it made the header too crowded.
  * When the header runs out of space, the session title gives way first: it is shortened, and left out once too little of it would remain. Only then is the project name shortened, in its middle.
  * The age counts from the latest change of phase or prompt, in minutes, then hours, then days. Within the first minute it reads `just`, as in `Done · just`. It only advances while the island is open; nothing ticks while it is collapsed.
  * A turn that the user interrupted ends as **Stopped** instead of Done, muted like any other resting card. That needs an explicit signal from the agent: a turn that merely fell silent ends as Done.
  * Body: the user's prompt on a single line (muted) behind an orange `>`, as on a command line, then at most **2 lines** of the reply as running text, without headings, code blocks, and tables. The sign tells the two apart even on a muted card.
  * Prompt and reply render **inline Markdown**: code is monospaced and orange, bold is bold, struck text recedes. Emphasis is slanted, but Chinese has no italics and gets a medium weight instead. Headings are bold, never larger. Marks that are part of the text stay, as in `2*3*4`, `5~10`, `src/*.swift`, or `__init__.py`.
  * **One text size (13 pt)** for everything, including the counts beside the notch. Weight and brightness set the parts apart. Color appears in few places only: the logo, the `>`, code, and the phase of sessions that need the user, which is yellow for waiting and red for an error, so that neither resembles the orange of the others.
  * Resting rows render in `.secondary` hierarchy and brighten smoothly to white on hover.

### Snow
* Snow falls behind the content of the open island, in the list as well as in the finish notice, as in Claude Desktop: dots in two sizes hop down a 7 pt grid, about one cell in 50 holds one, and they are dim enough to never compete with the text. It is the one deliberate decoration in the island, and it is never drawn while the island is collapsed.
* Half of the flakes stay on the bottom edge for 5 to 10 seconds and then melt. They leave a loose row of dots below the last line of text, like the one on the message box of Claude Desktop, and it follows the rounded corners.
* A snowflake button at the right end of the bar, in line with the ages of the rows, turns it on and off. It is white while on and muted while off. Snow is on at first, and the choice is remembered.
* With Reduce Motion the flakes stand still.

### Finish Notice
* When a session finishes its turn, successfully or not, the island opens by itself with only that session and at most **10 lines** of its reply as compact Markdown (links are plain text, so clicks always route to `FocusRouter`). A turn that the user interrupted opens nothing.
* **Code blocks** have no box around them. The font and the colors set them apart. Common languages are colored by a small highlighter of our own, in soft colors that avoid the yellow and red of the phases; code without a known language stays plain. A library is not worth it for 10 lines, since most run a JavaScript engine.
* It closes after 8 seconds, or as soon as the session goes on. While the pointer is inside it stays open, and it closes once the pointer leaves. Pushing the top edge turns it into the full list.
* If the rest of the reply arrives late, it is filled in. It never replaces what the user is looking at: an open list, or a notice under the pointer.

---

## 3. First-Run Onboarding & Setup Guide (Skydive-Inspired)

Inspired by OpenAI **Skydive** on macOS, LiteIsland replaces a traditional multi-tab Settings window with a **focused, translucent, 3-step Liquid Glass walkthrough** on first launch (re-openable anytime from the menu bar as **Setup & Status**).

### Visual Principles
* Frameless/minimal-chrome centered floating window using Liquid Glass / native vibrancy, generous whitespace, crisp SF Pro typography, and fluid step transitions.
* **Zero prompt-bombing:** Never trigger macOS system permission dialogs automatically on app launch. Always explain *why* in one plain sentence before opening System Settings.
* **Live Reactivity:** Permissions are polled while Step 2 is visible. The moment one is granted, its card shows **Done ✓** in the regular text color and the window returns to the front. Once Automation is granted, it advances by itself.

### The 3 Steps

1. **Step 1 — Welcome**
   * Miniature open island at the top of the window, over a wallpaper gradient.
   * One-line summary: *"Monitor Claude, Codex, Antigravity, and Pi from your notch. Click any card to jump straight back."*
   * Primary action: **Get Started**.

2. **Step 2 — Permissions**
   * Two cards, each with one plain sentence and an **Allow** button: **Automation** selects the exact terminal tab, **System & App Protection Override** picks the right window of a desktop app. The latter is marked **Optional**: setup counts as complete without it, and its card says that no agent needs it yet, because Claude and Codex open the exact conversation through a deep link. All text is English, like the rest of the app, even where System Settings is not.
   * **Allow** opens the matching page of System Settings and turns the card into a dashed *Complete in System Settings* slot.
   * A **guide** attaches to the System Settings window (right side, or left where the display ends). It hangs on that window as if by a spring, slightly overshooting when the window stops or a dialog needs more room (rigid with Reduce Motion). It lists the steps, highlights the current one, and follows the dialogs that open. macOS lists LiteIsland under *Recently Requested* for a while after its launch, so the guide points there first. Only once the user opens the file chooser instead does it offer LiteIsland's icon to drag into it. It shows only while System Settings is in front; its back button gives up and returns to setup.
   * Automation can only be granted after macOS has asked, so its **Allow** also triggers that prompt. This needs the terminal to be running; until then the card says so.
   * Before macOS 27.3 the second permission is a plain switch, so System Settings opens without a guide.
   * Footnote: **Screen Recording is never requested**, and without these permissions a click still brings the right app to the front. **Skip for Now** is always available.

3. **Step 3 — Connect Your 4 Agents & Try It Live**
   * Auto-detects installed tools on disk and renders 4 clean inset rows:
     * **Claude** (CLI & Desktop Code)
     * **Codex** (CLI & Desktop)
     * **Antigravity**
     * **Pi**
   * Each row shows its live status, a one-click **Connect / Disconnect** control, and the exact config/plugin path LiteIsland touches. Right after connecting, a short notice takes the place of the path if the agent needs something from the user, such as reloading open sessions.
   * Footer includes a **Send Test Card** button that puts a card into the real notch immediately, letting the user push the top edge and verify the feel before clicking **Done**. Clicking the card returns to setup.

---

## 4. Menu Bar Surface

After onboarding, LiteIsland lives quietly as a monochrome template menu bar icon with a minimal native menu. The icon shows the petals of the app icon as solid shapes with their overlaps cut out, 18 pt in size:
* **Setup & Status…** (reopens the Setup panel at the permissions)
* **Launch at Login** (toggle via `SMAppService.mainApp`; opens Login Items in System Settings if the user has turned it off there)
* **Capture 30s of Live Events** (writes a redacted file and reveals it in Finder)
* **Schema Drift (n)** (only if there is any; lists the agent, event, and unexpected field)
* **Quit LiteIsland**
