# LiteIsland

A minimal, native macOS 26+ notch island for monitoring your local AI coding agents and jumping straight back to the exact terminal tab or desktop app window in one click.

## Supported Agents (Deep Integration Only)

- **Claude** — Claude Code CLI & Claude Desktop (Code tab)
- **Codex** — Codex CLI & Codex Desktop
- **Antigravity** — Antigravity IDE / CLI
- **Pi** — Pi Coding Agent (`pi-liteisland` extension)

## Documentation

Read these documents before making product, architectural, visual, or security changes:

- [docs/PRODUCT.md](docs/PRODUCT.md) — Product scope, explicit non-goals, and per-agent behavior contracts
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — System design, data flow, iron laws, and module boundaries
- [docs/DESIGN.md](docs/DESIGN.md) — macOS 26+ Liquid Glass UI specification and Skydive-inspired onboarding flow
- [docs/SECURITY.md](docs/SECURITY.md) — Threat model, macOS TCC boundaries, and IPC / AppleScript safety rules
- [docs/ROADMAP.md](docs/ROADMAP.md) — Incremental implementation milestones with verification gates

## Build & Test

Requires **macOS 26+** and **Xcode 26+ / Swift 6.2+**.

```bash
swift build
swift test
```

Show the island with recorded demo sessions instead of live ones:

```bash
swift run LiteIsland --replay Fixtures/demo.jsonl
```

Push the pointer against the top screen edge above the notch to expand it.

## Install

Build the disk image, open it, and drag LiteIsland into Applications. Quit a running LiteIsland before you replace it.

```bash
./scripts/build-dmg.sh
```

`./scripts/build-app.sh` builds only `.build/LiteIsland.app`. Both sign ad hoc, so macOS asks for all permissions again after every update. The same goes for disk images from the **Build DMG** workflow on GitHub, whose first launch also has to be allowed under **Privacy & Security** in System Settings.

To keep the permissions across updates, optionally create a self-signed certificate once per Mac. It needs no Apple account, and later builds use it by themselves:

```bash
./scripts/create-signing-identity.sh
```
