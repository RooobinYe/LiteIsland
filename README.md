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
