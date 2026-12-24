# WindowFlow Roadmap

This roadmap tracks what has shipped, what is planned next, and what is intentionally out of scope. Priorities shift based on real-world feedback — open a [Feature Request](https://github.com/Abhijeet-ist/WindowFlow/issues/new/choose) to suggest or upvote ideas.

---

## Shipped

### `v0.1.0` — Core Engine & Safety Guards (2026-12-24)
- [x] Pure Swift 7-step decision engine (`WindowFlowCore`) with staged evaluation (`Local → CoreGraphics → Accessibility`)
- [x] Typing, menu/dialog/Spotlight/Mission Control, and drag guards
- [x] `Cmd-Tab` keyboard-switch protection and full-screen pause
- [x] Hold-to-pause modifier key and per-app exclusions / custom hover delays
- [x] In-memory **Why-Didn't-It-Switch Inspector** with P95 latency & **Copy Report**
- [x] `windowflow-probe` reliability & latency CLI probe
- [x] 18 unit tests and local build/release packaging scripts

### `v0.2.0` — Liquid Glass Edition (2026-12-25)
- [x] Adaptive Light ("Ice Mist") / Dark ("Obsidian Slate") Liquid Glass design system (`macOS 14+`)
- [x] Sliding Liquid Glass segmented tabs with directional transitions & `Cmd-1`–`Cmd-4`
- [x] Glowing custom sliders with cursor-following radial glow & calibrated ruler grooves
- [x] Apps search, cached app icons, pointing countdown pill, and keyboard-reachable delete
- [x] Always-visible Inspector KPI tiles, sliding filter, and outcome symbols + text
- [x] Auto-opening 3-step Onboarding wizard with hover `Preview` cancellation
- [x] Native menu bar SF Symbols and full Reduce Transparency / Reduce Motion / Increase Contrast support

---

## Next Up

### `v0.3.0` — Real-World Benchmarks & Distribution Polish
- [ ] Replace stylized concept previews with live macOS Light & Dark screenshots (Settings, Apps, Guards, Inspector, Onboarding)
- [ ] Scripted reliability & latency benchmarks across Safari, Chrome, VS Code, Terminal, Electron, and Java apps
- [ ] Multi-display, Spaces, and Stage Manager edge-case validation
- [ ] Automated CI workflow (`swift build` + `swift test` on macOS runners) for every PR
- [ ] Stable code signing / notarized builds (pending Apple Developer ID certificate)

### `v1.0.0` — Public Stable Milestone
- [ ] Verified `< 0.1%` idle CPU, `< 50 MB` footprint, and `< 50 ms` P95 added latency across target apps
- [ ] Zero known accidental switches during typing, dragging, menus, or `Cmd-Tab`
- [ ] Polished documentation, FAQ, and troubleshooting guide

---

## Planned Features

### `v1.1.0` — Deeper Control
- [ ] **Window-level rules** — Match specific windows by title pattern or accessibility role
- [ ] **Switchable profiles** — Quickly toggle presets for Coding, Design, or Presenting
- [ ] **Per-display configuration** — Different delays or pause states per monitor

### `v2.0.0` — Smart & Scriptable
- [ ] **Adaptive delay suggestions** — Optional local-only nudges when you frequently bounce back to the previous window
- [ ] **Global keyboard shortcuts** — Toggle WindowFlow or pause without clicking the menu bar
- [ ] **CLI automation** — Control enabled state, pause timers, and profiles from scripts

---

## Intentional Non-Goals

To keep WindowFlow fast, safe, and free of private APIs, the following are out of scope by design:

- **Focus without raising** — Requires private macOS WindowServer APIs.
- **Window tiling / snapping** — Better handled by dedicated tiling managers.
- **Switching internal panes inside a single app** — WindowFlow operates at the OS window level only.
- **Cloud sync, accounts, or telemetry** — Everything stays strictly on your Mac.
