# WindowFlow: Before and After Engineering Report

**Baseline:** Git tag `baseline-pre-optimization` (`1a89c0e`)  
**Current:** Branch `perf/fix-and-optimize`, `HEAD` (`fe331b8`, 21 commits ahead of baseline)  
**Machine / OS / Toolchain:** Apple M4 (`Mac16,12`, 10 cores, 24 GB RAM), macOS `27.2.1` (`26B131`), Apple Swift `6.4.2` (`swiftlang-6.4.2.1.9`), Command Line Tools (`/Library/Developer/CommandLineTools`), target `arm64-apple-macosx27.2.0`  
**Date:** December 24, 2026

> **Quick glossary of technical terms used in this report**
> - **Accessibility API (`AXUIElement`):** macOS's public inter-process API for inspecting and raising windows belonging to other apps.
> - **CoreGraphics (`CG`):** macOS graphics/window-server layer; `CGWindowListCopyWindowInfo` returns on-screen window metadata (bounds, layer, owner PID).
> - **IPC (Inter-Process Communication):** A call from WindowFlow to another process (such as WindowServer or a target app), which is much slower than local memory access.
> - **Ring buffer:** Fixed-size circular array that overwrites the oldest slot in constant time (`O(1)`) without shifting elements.
> - **`@unchecked Sendable`:** A Swift compiler opt-out asserting that a type is safe to share across threads even though the compiler cannot verify it.
> - **`cdhash`:** SHA-256 hash of a signed binary's code directory; macOS privacy permissions (TCC) pin ad-hoc signed apps to this hash.

---

## 1. Summary

Across 21 commits from `baseline-pre-optimization` (`1a89c0e`) to `fe331b8`, WindowFlow preserved its three-module boundary (`WindowFlowCore` imports `Foundation` only), fixed five of six behavioral bugs, and removed major idle, pointer-move, and Accessibility (AX) overhead.

Three most important results:
1. **Multi-window raising fixed live:** Step 4 compares windows rather than only apps, reuses the hovered `AXUIElement` instead of `windows.first`, and skips `app.activate()` for same-app switches.
2. **Event and IPC waste reduced structurally:** `1.5 s` polling stops once trusted, global monitors dropped from 6 to 1–2, per-move `Task` allocations are gone, and evaluation runs in Local → CoreGraphics → AX stages.
3. **Tests doubled with zero compiler warnings:** Unit tests rose from 9/9 to 18/18 passing.

Biggest remaining gap: **live CPU, wakeup, memory, and latency targets remain unmeasured**, and **Cmd-Tab vs. Dock click detection** is still open.

---

## 2. Scorecard

All baseline and `HEAD` build/test measurements below were collected on the same Apple M4 / macOS `27.2.1` / Swift `6.4.2` machine using identical flags (`-c release` for release builds; `libTestingMacros.dylib` plugin for `swift test`). The baseline was built in a detached `git worktree` at `1a89c0e` so the working copy was untouched. Each timing is from **1 run**.

| Metric | Before (`1a89c0e`) | After (`fe331b8`) | Change | Target (`WindowFlowbuild.md`) | Met? | Source |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Idle CPU — active (5 min) | Not measured | Not measured | Not measured | `< 0.1%` | Unknown | Needs manual GUI run (`docs/PERFORMANCE.md`) |
| Idle wakeups — active (5 min) | Not measured | Not measured | Not measured | Lower / near zero | Unknown | Needs manual GUI run (`docs/PERFORMANCE.md`) |
| Idle CPU — paused 1 hr (5 min) | Not measured | Not measured | Not measured | `< 0.1%` | Unknown | Needs manual GUI run (`docs/PERFORMANCE.md`) |
| Idle wakeups — paused 1 hr (5 min) | Not measured | Not measured | Not measured | Lower / near zero | Unknown | Needs manual GUI run (`docs/PERFORMANCE.md`) |
| CPU during rapid pointer movement (10 s) | Not measured | Not measured | Not measured | No target number specified | Unknown | Needs manual GUI run (`docs/PERFORMANCE.md`) |
| Memory before / with / after Settings | Not measured | Not measured | Not measured | `< 50 MB` | Unknown | Needs manual GUI run (`footprint`) |
| Added switch latency (P50 / P95) | Not measured | Not measured | Not measured | `< 50 ms` at P95 | Unknown | Needs AX-trusted `windowflow-probe --trials 40` |
| Switch success rate | Not measured | Not measured | Not measured | `>= 95%` (Stage 0 gate) | Unknown | Needs AX-trusted `windowflow-probe --trials 40` |
| Unit tests (`swift test`, 1 run) | 9/9 passed (0.004 s) | 18/18 passed (0.007 s) | +9 tests (+0.003 s) | Pass every check | Yes | Baseline worktree & `HEAD` `swift test` |
| Release build time (`-c release`, 1 run) | 28.96 s | 29.42 s | +0.46 s (no clear change) | — | — | Baseline worktree & `HEAD` `swift build -c release` |
| Swift compiler / concurrency warnings | 0 | 0 | 0 | 0 | Yes | Baseline worktree & `HEAD` build logs |
| Linker warnings (`ld: warning:`, CLT paths) | 6 | 6 | 0 | — | — | Baseline worktree & `HEAD` build logs (toolchain noise) |
| SwiftPM sandbox cache warnings | 2 | 2 | 0 | — | — | Baseline worktree & `HEAD` build logs (sandbox noise) |
| Release binary size (`.build/release/WindowFlow`) | 1,452,920 B (1.39 MiB) | 1,718,744 B (1.64 MiB) | +265,824 B (+18.3%, **regression**) | — | — | `stat -f "%z"` on baseline worktree & `HEAD` |
| Total Swift LOC (13 files) | 3,435 (3,162 src + 273 test) | 5,252 (4,440 src + 812 test) | +1,817 (+52.9%; +40.4% src, +197.4% test) | — | — | `wc -l` on baseline worktree & `HEAD` |
| `WindowFlowCore` external imports | `Foundation` only (4/4) | `Foundation` only (4/4) | No change | Pure (`Foundation` only) | Yes | `grep -rn "^import " Sources/WindowFlowCore/` |
| `@unchecked Sendable` types | 5 | 4 (all documented) | -1 | Reduce & justify | Yes | `grep -rn "unchecked Sendable" Sources/` |
| Active global `NSEvent` monitors | 6 | 1 (typing OFF) / 2 (ON) | -4 to -5 | Structural reduction | Yes (code) | `InputMonitor.swift` diff |
| Idle `1.5 s` polling timer when trusted | 1 (no tolerance) | 0 | -1 | Stop once trusted | Yes (code) | `AppCoordinator.swift` diff |

**Explicit regressions / trade-offs:**
- Release binary grew by **265,824 bytes (+18.3%)** due to `WindowMatcher`, staged engine types, explicit `AXError` name mapping, and the compiler-embedded `_swift_task_deinitOnExecutorMainActorBackDeploy` helper for macOS 14 compatibility.
- Source code grew by **+1,278 LOC (+40.4%)** and test code by **+539 LOC (+197.4%)**.
- Release build time differed by `+0.46 s` across 1 run each — within normal run-to-run variation (**no clear change**).
- No AutoRaise comparison was performed because AutoRaise was not measured on this machine under the same conditions.

---

## 3. Bugs Fixed

| Bug | Before (User Saw) | Root Cause | Fix | After (Now) | Commit | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **1. Pause for 1 hour never resumes** | Clicking "Pause for 1 Hour" stopped hover switching permanently until opening a menu or changing a setting. | `syncMonitoringState()` stopped `InputMonitor`, and `startPermissionWatcher()` never re-checked expiry. No wake observer or restart cleanup existed. | Added pure `WindowFlowSettings.remainingPauseInterval(at:)`, a one-shot `DispatchWallTime` timer (`leeway: 1 s`), `didWakeNotification` re-sync, and expired-pause cleanup/save on restart and wake. | Auto-resumes when the wall-clock deadline passes, after sleep/wake, or on relaunch past expiry. | `07d841c` | **Verified by test** (core interval logic); live timer/sleep **Unverified** |
| **2. Wrong window raised in multi-window apps** | Hovering between two windows of the same app (e.g., two Brave windows) did nothing, or raised the wrong window (`windows.first`). | `cgWindowID(for:)` always returned `nil`, `raiseAndActivate` passed `point: nil` and fell back to `windows.first`, and Step 4 compared only `target.pid == frontPID`. | Added pure `WindowMatcher` (PID + bounds + title, returns `nil` on ambiguity — never `first`), added `frontmostWindowKey` comparison in Step 4, and cached the hovered `AXUIElement` behind a serial-queue token for reuse at raise time. Added `AXUIElementGetPid` + bounds verification and same-app window focus verification. | Exact hovered window is raised without a second hit test; switching between windows of the same app works. | `65e008a` | **Verified by test** (`WindowMatcher`, Step 4); **Verified manually** (Brave Browser two-window layout confirmed working by user) |
| **3. Bringing IDE forward pushed hidden browser window back up** | With two browser windows and an IDE behind one, bringing the IDE forward could disturb z-order and push the browser back up. | Old `06:13` bundle was still being run (`windows.first` + `app.activate()`). In the new code, `app.activate(options: [])` was also still called when the target app was already frontmost. | Skipped `app.activate(options: [])` when `wasSameAppFrontmost == true`; only calls `AXRaise` + `kAXMainAttribute` on the target window. Repackaged `dist/WindowFlow.app`. | Same-app switches leave app activation untouched; user confirmed Brave + IDE layout works cleanly. | `8a454ab` | **Verified manually** (confirmed by user: "done woking perfect and fine now") |
| **4. Per-app delay shorter than global delay cannot fire early** | With global delay `200 ms` and an app rule at `40 ms`, hovering that app still waited `200 ms`. | `handlePointerMoved` always scheduled `settings.hoverDelayMs`. | Added `WindowFlowSettings.initialDwellDelayMs` (`min(global, shortestNonExcludedCustom)`). Early wakes on apps with no custom rule re-arm silently without noisy `.waiting` log entries. | Shorter, equal, and longer per-app delays all fire at their configured duration. | `01423bc` | **Verified by test**; live feel **Unverified** |
| **5. Dock clicks and notifications treated as Cmd-Tab** | Clicking a Dock icon or notification locks hover switching on whatever window was under the pointer. | `InputMonitor` forwards every non-WindowFlow `didActivateApplicationNotification` to `handleKeyboardSwitch`. | **Not fixed.** Prepared `cmdtab_probe.swift` to test real signals. Two runs printed `AXIsProcessTrusted: false`, proving only that `CGEventSource.secondsSinceLastEventType` is quantized to `0.5 s` buckets when untrusted. | Behavior unchanged until a trusted trace proves a reliable public signal. | — | **Unverified / Open** |
| **6. Stuck mouse button or modifier state** | Releasing a mouse button or pause modifier over WindowFlow's own windows could leave drag/pause guard stuck `true`. | Global `NSEvent` monitors do not receive events targeting the app's own windows. | Replaced cached state with live `NSEvent.pressedMouseButtons != 0` and `CGEventSource.flagsState(.combinedSessionState)` queries; removed the 4 replaced monitors (`drag`, `down`, `up`, `flagsChanged`). Kept existing re-arm behavior (next `mouseMoved` re-arms). | Live OS state is queried at evaluation time, preventing stuck button/modifier flags. | `050335e` | **Unverified** (compiled only; needs manual test releasing over Settings) |
| **7. Stale onboarding practice switches** | Hovering A → B → A rapidly or leaving the Onboarding practice step caused late card flips. | Uncanceled `DispatchQueue.main.asyncAfter` blocks. | Stored `@ObservationIgnored` `DispatchWorkItem` + UUID guard on `OnboardingUIState`; canceled before every new hover and in `.onDisappear`. | Stale practice switches are canceled and never flip cards late. | `b7bef77` | **Unverified** (compiled only; needs manual test) |

---

## 4. Upgrades by Phase

| Phase | Commits | Summary of Changes |
| :--- | :--- | :--- |
| **Phase 1: Behavioral bugs** | `07d841c`, `65e008a`, `01423bc`, `050335e`, `b7bef77` | Pause wall-clock expiry + wake observer; public `WindowMatcher` + hovered `AXUIElement` token reuse + window-level `alreadyFrontmost`; `initialDwellDelayMs`; live `pressedMouseButtons` / `flagsState` queries (4 monitors removed); cancelable Onboarding practice switches. Issue 4 (Cmd-Tab) paused pending trusted trace. |
| **Phase 2: CPU and events** | `a205d72`, `2538beb`, `413bb6a`, `180004c` | Stopped `1.5 s` permission polling once trusted (rechecks on app activation, wake, dwell evaluation, menu open, and `com.apple.accessibility.api` hint); always-on `didActivateApplicationNotification` for frontmost app tracking; `.keyDown` monitor attached only when `typingGuardEnabled == true`; removed per-move `Task` allocation (using `MainActor.assumeIsolated` when `Thread.isMainThread`), single `NSEvent.mouseLocation` read, `OSAllocatedUnfairLock`-cached primary display height; single reused `DispatchSourceTimer` with `5 ms` leeway and pure `DwellTimerGate`. |
| **Phase 3: AX and window detection** | `cef5143`, `5d38c44`, `8a454ab` | Split `DecisionEngine` into Local → CoreGraphics → Accessibility stages with parity tests; single front-to-back `scanWindowList` pass filtering cheaply before bundle-ID lookup; `OSAllocatedUnfairLock` PID → bundle-ID cache evicted on `didTerminateApplicationNotification`; skipped AX calls for disabled guards; lazy `kAXTitleAttribute` lookup (only when `windowID == nil` or Inspector visible); kept `0.15 s` AX timeout and 45 ms bounded verification loop; skipped `app.activate()` when same app is already frontmost. |
| **Phase 4: Memory and UI** | `d2ff6e0`, `77366c5`, `b2ca2a4`, `48da4cd`, `2c66373` | Fixed-capacity `O(1)` ring buffer for `DecisionLog` (same newest-first order, single lock in `formattedReport`, no coalescing); `recentEntries` published and AX titles fetched only while Inspector is visible; `NSWindowDelegate.windowWillClose` releases Settings and Onboarding windows; 300 ms debounced settings saves on serial `settingsIOQueue` flushed synchronously in `applicationWillTerminate`; narrowed `StatusBarController` observation to `statusIconState` and removed double `rebuildMenu()`. |
| **Phase 5: Cleanup** | `7ad9c6c`, `3bf3684`, `9695cba`, `fe331b8` | Removed `@unchecked Sendable` from `DecisionEngine`, stopped sharing `JSONEncoder`/`JSONDecoder` in `SettingsStore`, documented the 4 remaining `@unchecked Sendable` types; replaced repeated `DateFormatter()` with `date.formatted(...)`, guarded `onAppActivatedBySystem` when `respectKeyboardSwitching == false`, added `distanceSquared(to:)`; added readable `describeAXError`, `resolveAXWindowDetailed`, and `.invalidUIElement` → `.targetGone`; doubled unit test count (9 → 18); updated `README.md`. |
| **Phase 6: Verification** | *(docs only)* | Repeated measurable baseline checks (`swift build`, `swift build -c release`, `swift test`, LOC, binary size, warning count, `windowflow-probe --list`, `codesign`), repackaged `dist/WindowFlow.app` from `fe331b8`, updated `docs/PERFORMANCE.md` with comparison tables and a 20-item manual checklist. |

---

## 5. Architecture Changes

### Before (`baseline-pre-optimization`, `1a89c0e`)

```mermaid
flowchart TD
    M1["mouseMoved (up to 120-1000 Hz)"] --> T1["Spawn Task + re-read mouseLocation + CGDisplayBounds"]
    T1 --> DT1["Destroy and recreate DispatchSourceTimer (no leeway)"]
    P1["1.5s Timer (forever, 0 tolerance)"] --> P2["AXIsProcessTrusted + frontmostApplication"]
    DT1 --> SNAP["queue.async: CGWindowList (2 passes) + 5x AX IPC + AXTitle"]
    SNAP --> EVAL1["DecisionEngine.evaluate (all checks AFTER IPC)"]
    EVAL1 -- "skip / wait" --> LOG1["DecisionLog insert(at: 0) + copy 250 entries to UI"]
    EVAL1 -- "same app (pid == frontPID)" --> SIL1["Silent skip (breaks multi-window)"]
    EVAL1 -- "different app" --> RAISE1["Second lookup (point: nil) -> windows.first + AXRaise + app.activate()"]
```

### After (`HEAD`, `fe331b8`)

```mermaid
flowchart TD
    M2["mouseMoved (1-2 monitors total)"] --> H2["MainActor.assumeIsolated (0 Task) + cached display height"]
    H2 --> DT2["Reuse 1 DispatchSourceTimer (5 ms leeway) + DwellTimerGate"]
    OBS["NSWorkspace observers (activation, wake, terminate, screen params)"] --> STATE["Update frontmost app, trust, PID cache, display height"]
    DT2 --> SA["Stage A (Local, 0 IPC): trust, pause, live button/modifier, typing"]
    SA -- "blocked" --> LOG2["Ring buffer append (UI copy only if Inspector open)"]
    SA -- "pass" --> SB["Stage B (CG, 1 pass, PID cache, 0 AX): busy overlays, surface, Cmd-Tab, rules"]
    SB -- "blocked / wait" --> LOG2
    SB -- "pass" --> SC["Stage C (AX, enabled guards only): focused checks + resolve AXUIElement once"]
    SC -- "same window" --> SIL2["Silent skip"]
    SC -- "performSwitch" --> RAISE2["Reuse AXUIElement token + AXRaise + kAXMain + activate() only if other app"]
    RAISE2 --> VERIFY["Verify frontmost app (+ focused window if same app, <= 45 ms)"]
    VERIFY --> LOG2
```

### Key Code Excerpts

**1. Constant-time ring buffer append (`Sources/WindowFlowCore/DecisionLog.swift`):**
```swift
public func append(_ entry: DecisionEntry) {
    lock.lock()
    buffer[head] = entry
    head = (head + 1) % capacity
    if count < capacity {
        count += 1
    }
    lock.unlock()
}
```

**2. Single reused dwell timer with stale-fire gate (`Sources/WindowFlowMac/AppCoordinator.swift`):**
```swift
let deadline = DispatchTime.now() + .milliseconds(max(1, afterMs))
dwellTimerGate.arm(fireAtNanoseconds: deadline.uptimeNanoseconds)
timer.schedule(deadline: deadline, repeating: .never, leeway: .milliseconds(5))
```

**3. Skipping `app.activate()` on same-app switches and explicit AX error capture (`Sources/WindowFlowMac/WindowService.swift`):**
```swift
AXUIElementSetMessagingTimeout(axWin, axTimeoutSeconds)
let raiseError = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
if raiseError == .invalidUIElement {
    return .targetGone
}
let mainError = AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)
let activated = wasSameAppFrontmost ? true : app.activate(options: [])
```

**Key differences:**
- **No IPC before local guards:** Drags, active typing, pause key, paused state, and missing trust return before touching CoreGraphics or Accessibility.
- **No second hit test / no `windows.first`:** The exact hovered `AXUIElement` is stored behind a serial-queue-owned token (max 4 entries) and consumed or explicitly released; fallback public matching returns `nil` when ambiguous.
- **Zero-polling steady state:** Once Accessibility is trusted, neither trust nor frontmost app is polled.
- **No main-thread disk writes or hidden UI churn:** Settings save on a serial utility queue (300 ms debounce + flush on quit); Inspector copies and AX titles are skipped while closed.

---

## 6. Original Findings Tracker (`windowflow_analysis_report.md`)

Every audit item (P0, P1, P2) and behavioral bug from the original analysis report:

| # | Original Report Item | Status | Commit(s) / Reason |
| :--- | :--- | :--- | :--- |
| P0-1 | Stop `1.5 s` permission & frontmost-app polling timer | **Done** | `a205d72` — stops once trusted; observes `didActivateApplicationNotification`, wake, dwell evaluation, menu open, and `com.apple.accessibility.api`. |
| P0-2 | Eliminate 4 unnecessary global `NSEvent` monitors; gate `.keyDown` | **Done** | `050335e`, `2538beb` — replaced 4 monitors with live OS queries; `.keyDown` active only when `typingGuardEnabled == true`. (`CGEventSource.secondsSinceLastEventType` proved quantized to 0.5 s and was rejected for typing guard.) |
| P0-3 | Eliminate per-move `Task`, double `mouseLocation`, `CGDisplayBounds`, timer churn | **Done** | `413bb6a`, `180004c` — direct `MainActor.assumeIsolated`, reused `point`, cached display height, conditional `Date()`, single reused `DispatchSourceTimer` with `5 ms` leeway + `DwellTimerGate`. |
| P0-4 | Staged lazy evaluation (Local → CG → AX) | **Done** | `cef5143`, `5d38c44` — implemented in `WindowFlowCore` and wired in `AppCoordinator`. |
| P0-5 | Avoid per-window `NSRunningApplication` lookups; single-pass window list | **Done** | `5d38c44` — cached static CG window levels, cheap pre-filtering, `OSAllocatedUnfairLock` PID → bundle-ID cache evicted on termination, single front-to-back scan. |
| P0-6 | Reuse hovered `AXUIElement`, stop calling `windows.first`, lazy title fetch | **Done** | `65e008a`, `5d38c44`, `77366c5` — token-cached `AXUIElement`, public `WindowMatcher` (no `windows.first`), lazy `kAXTitleAttribute` (fetched only when `windowID == nil` or Inspector visible). |
| P1-7 | Debounce `SettingsStore.save()` off `@MainActor` | **Done** | `48da4cd` — 300 ms debounce on serial `settingsIOQueue`, flushed in `applicationWillTerminate`. |
| P1-8 | Ring-buffer `DecisionLog` + lazy Inspector sync + coalesce skips | **Partly** | `d2ff6e0`, `77366c5` — ring buffer and lazy Inspector publishing are done. **Coalescing skipped** pending user approval because it changes what the Inspector displays. |
| P1-9 | Release `SettingsWindow` and `OnboardingWindow` on close | **Done** | `b2ca2a4` — cleared via `NSWindowDelegate.windowWillClose(_:)`; weak-reference/memory drop still needs manual verification. |
| P1-10 | Replace 5 ms `Thread.sleep` activation loop with `DispatchSemaphore` | **Skipped** | Cannot be proven faster without live AX benchmarking on this Mac, and a semaphore on `didActivateApplicationNotification` misses same-app window switches and risks deadlocking the delivering thread. |
| P2-1 | Avoid repeated `DateFormatter()` allocations | **Done** | `7ad9c6c` — replaced with `date.formatted(date: .omitted, time: .shortened)`. |
| P2-2 | Narrow `withObservationTracking` in `StatusBarController` | **Done** | `2c66373` — tracks only `statusIconState`, skips unchanged image assignment. |
| P2-3 | Remove double menu build (`showMenu` + `menuNeedsUpdate`) | **Done** | `2c66373` — `menuNeedsUpdate(_:)` is the single rebuild trigger. |
| P2-4 | Guard `onAppActivatedBySystem` when `respectKeyboardSwitching == false` | **Done** | `7ad9c6c`. |
| P2-5 | Replace `identityKey` `String` with `WindowIdentityKey` enum | **Skipped** | Broad public API refactor with low benefit; `identityKey` runs only on dwell-timer fires, not on `mouseMoved`. |
| P2-6 | Add `[String: AppRule]` dictionary index | **Skipped** | Typical rule lists hold 0–10 entries; linear scan avoids duplicate state and hashing overhead. |
| P2-7 | Single lock acquisition in `DecisionLog.formattedReport` | **Done** | `d2ff6e0`. |
| P2-8 | Avoid `.squareRoot()` in distance threshold check | **Done** | `7ad9c6c` — added `distanceSquared(to:)`. |
| P2-9 | Remove dead `BusyReason` enum | **Skipped** | Public type in `WindowFlowCore`; removing it saves no runtime cost and would be a breaking change. |
| P2-10 | Tighten `@unchecked Sendable` (5 types) | **Partly** | `7ad9c6c` — removed from `DecisionEngine` and hardened `SettingsStore`; 4 remain with explicit thread-safety justifications. |
| Bug 1 | Pause for 1 hour never auto-resumes | **Done** | `07d841c`. |
| Bug 2 | Multi-window `raiseAndActivate` picks `windows.first` | **Done** | `65e008a`, `8a454ab`. |
| Bug 3 | Stuck mouse button / modifier state in global monitors | **Done** | `050335e`. |
| Bug 4 | Shorter per-app `customDelayMs` cannot fire early | **Done** | `01423bc`. |
| Bug 5 | Non-keyboard activations trigger Cmd-Tab protection | **Skipped / Open** | Requires a trusted `cmdtab_probe.swift` trace on macOS 27.2.1 before choosing a detection API. |
| Bug 6 | Onboarding practice cards can drift | **Done** | `b7bef77`. |

**Report claims that proved wrong or incomplete during implementation:**
- `CGEventSource.secondsSinceLastEventType` was suggested in the prompt/discussions as a possible `.keyDown` replacement, but empirical runs on macOS `27.2.1` showed `0.5 s` bucket quantization — too coarse for a 350–500 ms typing guard.
- The report's `DispatchSemaphore` recommendation for activation verification overlooked same-app window switches (no activation notification fires) and notification-thread deadlock risk.
- Checking `WindowFlow` against real multi-window layouts also showed that `DecisionEngine` Step 4 compared only PIDs (not windows) and that `app.activate()` was unnecessarily called on same-app switches.
- The report recommended `DecisionLog` coalescing unconditionally, which would alter Inspector output without user approval.

---

## 7. Limitations and Next Steps

### Open Risks & Untested Cases
1. **Live performance targets unverified:** Idle CPU (`< 0.1%`), wakeups, rapid pointer-movement CPU, memory (`< 50 MB`), and P95 switch latency (`< 50 ms`) have **not** been measured yet for either baseline or `HEAD`.
2. **Cmd-Tab vs. Dock click / notifications (Phase 1 Issue 4):** Still unfixed. Any non-WindowFlow app activation locks the window under the pointer until the pointer enters another window.
3. **Ad-hoc signing resets Accessibility on rebuild:** Every rebuild changes the binary `cdhash`, forcing the user to toggle WindowFlow off/on in **System Settings → Privacy & Security → Accessibility**. (Current `dist/WindowFlow.app` `cdhash`: `H"c891d44d30f78b0b8d5843c46e644f50e4fabe9c"`.)
4. **Ambiguous identically-stacked windows:** When two windows of the same app have identical bounds and no distinguishing title (and hit-testing misses), `WindowMatcher` intentionally returns `nil` and records `raiseFailed` rather than guessing `windows.first`. Real-world frequency is untested.
5. **Typing vs. menu guard precedence:** Because Stage A (Local) now runs before CG/AX stages, if a user is actively typing while a menu, Spotlight, or dialog is open simultaneously, the logged reason is `typingGuardActive` instead of `menuOpen` / `spotlightOpen` / `dialogOpen`.
6. **Settings / Onboarding deallocation:** Cleared in `windowWillClose`, but not yet confirmed via Instruments Leaks or `footprint`.
7. **`/Applications/WindowFlow.app` is stale:** Only `dist/WindowFlow.app` has been updated to `fe331b8`; `/Applications/WindowFlow.app` still holds the `06:13` baseline binary until `./scripts/release.sh --release` is run.
8. **Environment gap:** `docs/PERFORMANCE.md` is untracked, and `perf/fix-and-optimize` has not been merged into `main`.

### Prioritized Next Steps
1. **Install & run the Phase 6 manual checklist:** Execute `./scripts/release.sh --release`, re-enable Accessibility, and verify multi-window Safari/Chrome/VS Code, Finder/Terminal/iTerm2, two displays, Spaces, full screen, Stage Manager, drag, open menus, Spotlight, Mission Control, typing, pause expiry across sleep, permission revocation/re-grant, and debounced save flush on quit.
2. **Collect real runtime metrics:** Run `windowflow-probe --trials 40`, two 5-minute `top` idle captures (active and paused), 10 s rapid-pointer `top`, and `footprint` before/during/after Settings; record results in `docs/PERFORMANCE.md`.
3. **Finish Cmd-Tab detection:** Grant Accessibility to your terminal (`AXIsProcessTrusted: true`), re-run `cmdtab_probe.swift` with WindowFlow paused, and implement the proven distinction.
4. **Decide on local code signing:** Create a trusted self-signed certificate (`WindowFlow Local Dev`) in Keychain Access if you want Accessibility trust to persist across rebuilds.
5. **Optional polish:** Decide whether to enable `DecisionLog` skip coalescing and whether to commit `docs/PERFORMANCE.md` and `docs/OPTIMIZATION_REPORT.md` before merging `perf/fix-and-optimize` into `main`.
