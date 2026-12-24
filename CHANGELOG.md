# Changelog

All notable changes to **WindowFlow** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

- Public project homepage via GitHub Pages (`docs/`), `CHANGELOG.md`, `ROADMAP.md`, `PRIVACY.md`, `CONTRIBUTING.md`, and structured GitHub Issue/PR templates.

## [0.2.0] — 2026-12-25

**Liquid Glass Edition** — Ground-up UI redesign across Settings, Inspector, Apps, Onboarding, and the menu bar, with zero changes to `WindowFlowCore` or `WindowFlowMac`.

### Added
- **Liquid Glass Design System (`Sources/WindowFlowApp/DesignSystem/`):**
  - Adaptive Light ("Ice Mist") and Dark ("Obsidian Slate") color tokens with darkened Light-mode status and accent colors targeting `>= 4.5:1` contrast.
  - Translucent behind-window blur (`NSVisualEffectView` `.behindWindow` with `.hudWindow` / `.underWindowBackground`) and directional optical specular rims.
  - Availability-gated styling for macOS 26+/27+ with clean macOS 14–15 fallbacks.
  - Automatic solid high-contrast surfaces under **Reduce Transparency**, instant transitions under **Reduce Motion**, and boosted borders under **Increase Contrast**.
- **Sliding Liquid Glass Tabs (`LiquidGlassSegmentedTabs`):** Spring-animated capsule navigation for **General**, **Apps**, **Guards**, and **Inspector** (plus the Inspector outcome filter) with directional content slide transitions and `Cmd-1`–`Cmd-4` shortcuts.
- **Custom Glowing Sliders & Calibrated Ruler Grooves (`LabeledSliderRow`):** Optical capsule thumb with cursor-following radial hover glow, continuous drag tracking that settles onto snapped values on release, no blue focus rectangle (`.focusEffectDisabled()`), keyboard arrow navigation, VoiceOver adjustable actions, and mathematically aligned etched grooves with major labels beneath every slider.
- **Minimal App Main Menu:** Standard `Cmd-W` (Close Window), `Cmd-X/C/V/A` (Edit), and `Cmd-Q` (Quit) responder shortcuts inside the `.accessory` app.
- **Settings Enhancements:**
  - **General:** Hero status card with quick **Pause 1 hr / Resume** control and selectable delay preset cards (`Instant`, `Balanced`, `Calm`) with high-contrast `Custom` indicator.
  - **Apps:** Search bar filtering by app name or bundle ID, lazy cached real app icons with generic fallback, pointing countdown pill, aligned `ms` + stepper capsule, explicit symbol + status labels, keyboard-reachable delete button, and context menu.
  - **Guards:** Control-Center-style circular icon badges (`GlassIconBadge`) for Safety Guards and Focus Etiquette.
  - **Inspector:** Always-visible KPI tiles (`Switched`, `Skipped`, `Failed`, `P95 added` with `—` placeholder), circular glass `Copy Report` / `Clear` buttons, and `+X.X ms` latency pills.
- **First-Launch Onboarding Auto-Open:** Automatically opens the 3-step setup wizard when `hasCompletedOnboarding` is `false`.
- **Menu Bar SF Symbols:** Template SF Symbols on native `NSMenu` items for faster scanning while preserving the 3 distinct status-bar icon shapes.
- **Release Docs:** Added `docs/REDESIGN_BASELINE.md` with build, test, binary-size, and launch-footprint comparison.

### Changed
- **Onboarding Practice Step:** Explicitly labeled **`Preview`**; leaving a mock window now cancels its pending switch immediately.
- **Onboarding Privacy Badge:** Clarified as `"100% on-device · Only typing timing is checked, never keystrokes"` after verifying `InputMonitor.swift` and `DecisionLog.swift`.
- **Window Activation:** Replaced deprecated `NSApp.activate(ignoringOtherApps: true)` with `NSApp.activate()`.
- **CLT 27.2 Compatibility:** Stored UI hover/interaction state in `@Observable` classes rather than `@State` macros so builds succeed with Apple Command Line Tools without full Xcode.
- **App Bundle Version:** Bumped `CFBundleShortVersionString` to `0.2.0` and `CFBundleVersion` to `2`.

### Fixed
- Eliminated `.glassEffect` text ghosting/invisibility on active segmented tabs and header-bar refraction artifacts while scrolling Settings.
- Removed cluttered per-step native slider tick marks and the rectangular blue keyboard focus box on custom sliders.
- Fixed opaque blue fill bleeding through the left edge of the slider capsule thumb.
- Aligned `AppRuleRow` delay readout and `Stepper` controls cleanly and replaced partial inset list separators with full-width dividers.

### Metrics & Trade-offs
- Unit tests: `18/18` passing (`0.007 s`).
- Fresh-launch runtime (Settings closed): `0.0%` CPU, `14 MB` footprint (target `< 50 MB`).
- Release binary size: `1.6M` → `2.5M` (`+0.9M`) due to the expanded SwiftUI UI layer and macOS 26 availability branches.

## [0.1.0] — 2026-12-24

Initial public release of WindowFlow.

### Added
- **Pure Swift Decision Engine (`WindowFlowCore`):** Deterministic 7-step hover-to-focus engine, settings schema, `WindowMatcher`, `DwellTimerGate`, and atomic JSON persistence (`~/Library/Application Support/WindowFlow/settings.json`).
- **Safety Guards:** Typing guard (timestamp-only, adjustable quiet window), menu/dialog/Spotlight/Mission Control guard, drag guard, full-screen pause, `Cmd-Tab` keyboard-switch protection, and configurable hold-to-pause modifier key.
- **Per-App Rules:** Exclude apps or set custom hover delays (`0–1000 ms`), addable via **Pick App by Pointing** or the menu bar.
- **Why-Didn't-It-Switch Inspector:** Bounded 250-entry in-memory O(1) ring buffer (`DecisionLog`) with filtering, P95 added latency, and one-click **Copy Report**.
- **Staged macOS Integration (`WindowFlowMac`):** Local → CoreGraphics → Accessibility staged evaluation on a dedicated background serial queue (`0.15s` AX timeout), event-driven permission/app-activation observation, and optional Launch at Login (`SMAppService`).
- **Menu Bar App (`WindowFlowApp`):** Custom template icons (active / paused / needs permission), single-click toggle, double/right/Control-click menu, Onboarding, and Settings.
- **Diagnostics & Packaging:** `windowflow-probe` CLI reliability/latency probe, `18` unit tests, `scripts/build-app.sh`, `scripts/release.sh`, and `scripts/package-release.sh`.
- **Licensing:** Released under GNU GPL v3.0 (`LICENSE`).

[Unreleased]: https://github.com/Abhijeet-ist/WindowFlow/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/Abhijeet-ist/WindowFlow/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/Abhijeet-ist/WindowFlow/releases/tag/v0.1.0
