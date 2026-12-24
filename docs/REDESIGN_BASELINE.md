# WindowFlow UI Redesign — Baseline & Final Report

- **Date:** 2026-12-25
- **Baseline ref:** `baseline-pre-redesign` (`9db8792`)
- **Final branch / HEAD:** `feat/liquid-glass-ui` (UI redesign commits `603dbc1`–`1998910`)
- **OS / Toolchain:** macOS 27.2.1 (`26B131`), Swift 6.4.2, SDK `macosx27.2`
- **Deployment target:** `.macOS(.v14)` (`Package.swift`, `LSMinimumSystemVersion = 14.0`)

## Build, Test & Binary Comparison (Verified)

| Metric | Baseline (`baseline-pre-redesign`) | Post-Redesign (`feat/liquid-glass-ui`) | Change |
| :--- | :--- | :--- | :--- |
| `swift build` | `2.49 s` (0 Swift warnings) | `2.55 s` (0 Swift warnings) | `+0.06 s` |
| `swift build -c release` | `4.90 s` (0 Swift warnings) | `7.12 s` via `release.sh` (0 Swift warnings) | `+2.22 s` |
| `swift test` | `18/18` in `0.007 s` | `18/18` in `0.007 s` | Unchanged |
| Release binary size (`WindowFlow`) | `1.6M` | `2.5M` | **`+0.9M` (got worse; expected from richer SwiftUI views & macOS 26 availability branches)** |
| `WindowFlowCore` / `WindowFlowMac` changes | — | **0 lines changed** | Unchanged |
| Code signature (`cdhash`) | `H"c891d44d30f78b0b8d5843c46e4fabe9c"` | `H"573d81e22e5c8bb97f2d9752de4f63f9caa668eb"` | Changed (ad-hoc sign — re-enable Accessibility once) |

## Runtime Measurements (Installed `/Applications/WindowFlow.app`)

| Metric | Baseline | Post-Redesign (`PID 94219`) | Status |
| :--- | :--- | :--- | :--- |
| Launch CPU (`ps %cpu`) | Pending (not captured) | `0.0%` | Within `< 0.1%` target |
| Footprint — freshly launched (Settings closed) | Pending (not captured) | **`14 MB`** (`RSS 74,288 KB`, shared libs included) | Within `< 50 MB` target |
| Idle CPU / wakeups (5 min, mouse still) | Pending | Pending manual run | Needs 5-min test |
| Footprint — Settings / Inspector open (250 entries) | Pending | Pending manual run | Needs GUI interaction |
| Footprint — 10 s after closing Settings (deallocation check) | Pending | Pending manual run | Needs GUI interaction |

## Manual Visual & QA Checklist

Because this automated session cannot click through live macOS windows or capture screenshots, please verify on `/Applications/WindowFlow.app`:

- [ ] Re-enable **Accessibility** for the newly signed `WindowFlow.app` (`cdhash` changed).
- [ ] **Light & Dark**, each over a bright and a busy wallpaper, active and inactive window.
- [ ] **Reduce Transparency**, **Reduce Motion**, and **Increase Contrast**.
- [ ] **Keyboard-only & VoiceOver** navigation across Settings (`Cmd-1`–`Cmd-4`, `Cmd-W`, `Cmd-C/V/A` in search, `AppRuleRow` delete buttons, Inspector circle icon buttons) and Onboarding.
- [ ] **Sizes & truncation:** default (`760×540`) and minimum (`700×490`) Settings window, long app names, long bundle IDs.
- [ ] **States:** empty rules, search no-match, pointing countdown, empty Inspector, 250-entry Inspector scroll performance, permission-missing banner, paused state, fresh-install Onboarding auto-open, Onboarding Practice `Preview` cancelling on pointer leave.
- [ ] **Deallocation & 5-minute idle check:**
  ```bash
  PID=$(pgrep -x WindowFlow)
  footprint "$PID"   # before opening Settings, while Inspector open, 10 s after closing
  top -l 2 -s 300 -pid "$PID" -stats pid,command,cpu,mem,idlew,power
  ```
