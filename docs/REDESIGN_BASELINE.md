# WindowFlow UI Redesign Baseline (Phase 0)

- **Date:** 2026-12-25
- **Git ref:** `baseline-pre-redesign` (`9db8792`)
- **Branch:** `feat/liquid-glass-ui`
- **OS / Toolchain:** macOS 27.2.1 (`26B131`), Swift 6.4.2, SDK `macosx27.2`
- **Deployment target:** `.macOS(.v14)` (`Package.swift`)

## Build, Test & Binary Baseline (Verified)

| Check | Result | Notes |
| :--- | :--- | :--- |
| `swift build` | Pass (`2.49 s`) | 0 Swift warnings (pre-existing CLT linker search-path warnings only) |
| `swift build -c release` | Pass (`4.90 s`) | 0 Swift warnings |
| `swift test` | Pass (`18/18` in `0.007 s`) | Required `-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing` inside sandbox |
| Release binary size (`WindowFlow`) | `1.6M` | Same for `.build/out/Products/Release/WindowFlow` and `dist/WindowFlow.app/Contents/MacOS/WindowFlow` |

## Runtime Baseline (Pending Manual Capture)

> The automated sandbox cannot access `sysmond` (`pgrep`/`top`), GUI windows, or Accessibility trust, so live screenshots and runtime measurements require running `dist/WindowFlow.app` outside the sandbox.

| Metric | Value | How to Measure |
| :--- | :--- | :--- |
| Idle CPU — active (5 min, mouse still) | Pending | `top -l 2 -s 300 -pid "$PID" -stats pid,command,cpu,mem,idlew,power` |
| Idle wakeups — active (5 min, mouse still) | Pending | Same (`idlew`) |
| Memory — Settings never opened | Pending | `footprint "$PID"` |
| Memory — Settings / Inspector open | Pending | `footprint "$PID"` |
| Memory — 10 s after closing Settings | Pending | `footprint "$PID"` |

## Screenshot Baseline Checklist (Pending Manual Capture)

Capture against current `dist/WindowFlow.app` (tagged `baseline-pre-redesign`) before Phase 1 changes ship:

- [ ] Settings — General (Light & Dark)
- [ ] Settings — Apps (empty & populated, Light & Dark)
- [ ] Settings — Guards (Light & Dark)
- [ ] Settings — Inspector (empty & populated, Light & Dark)
- [ ] Onboarding — Steps 1, 2, 3 (Light & Dark)
- [ ] Menu bar dropdown (`NSMenu`, Light & Dark)
