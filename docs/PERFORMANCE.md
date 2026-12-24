# WindowFlow Performance Baseline & Tracking

## Environment

| Field | Value |
| :--- | :--- |
| **Date** | 2026-12-24 |
| **Baseline Git ref** | `baseline-pre-optimization` (`1a89c0e`) |
| **Final Git ref (Phase 6)** | `fe331b8` (branch `perf/fix-and-optimize`, 21 commits ahead of baseline) |
| **Machine** | Apple M4 (`Mac16,12`), 10 CPU cores, 24 GB RAM (`25,769,803,776` bytes) |
| **macOS** | 27.2.1 (Build `26B131`) |
| **Swift** | Apple Swift 6.4.2 (`swiftlang-6.4.2.1.9`, `clang-2100.4.1.1`) |
| **Toolchain** | Command Line Tools (`/Library/Developer/CommandLineTools`) |
| **Target** | `arm64-apple-macosx27.2.0` |
| **Signing status (dist)** | Ad-hoc (`com.windowflow.app`), `cdhash H"c891d44d30f78b0b8d5843c46e4fabe9c"` (was `H"91b2d6510a6e4b860be3c5ee404af794cc3fcbb0"`) |

## Build, Test & Footprint Comparison (Measurable in This Environment)

| Metric | Baseline (`1a89c0e`) | Post-Optimization (`fe331b8`) | Change |
| :--- | :--- | :--- | :--- |
| Debug build (`swift build`) | 1.85 s (0 Swift warnings) | 2.47 s (0 Swift warnings) | +0.62 s |
| Release build (`swift build -c release`) | 4.43 s (0 Swift warnings) | 6.50 s (0 Swift warnings) | +2.07 s |
| Unit tests (`swift test`) | 9/9 passed (0.003 s) | 18/18 passed (0.007 s) | +9 tests (+0.004 s) |
| Release binary size (`WindowFlow`) | `1.4M` (1,444,736 bytes) | `1.6M` | +~0.2M (staged logic, AX error names, `WindowMatcher`, back-deploy deinit helper) |
| Total Swift LOC (13 files) | 3,435 | 5,252 | +1,817 (includes +539 LOC of unit tests) |
| `WindowFlowCore` imports | `Foundation` only (4/4 files) | `Foundation` only (4/4 files) | Unchanged |
| `@unchecked Sendable` types | 5 | 4 (all documented) | -1 (`DecisionEngine`) |
| Always-on global `NSEvent` monitors | 6 | 1 (typing guard OFF) / 2 (ON) | -4 to -5 monitors |
| Idle `1.5 s` permission/app polling timers | 1 (infinite, 0 tolerance) | 0 when trusted (`tolerance: 0.3` when untrusted) | Eliminated when trusted |
| `windowflow-probe --list` | `Accessibility trusted: NO`, 3 apps | `Accessibility trusted: NO`, 3 apps | Same (sandbox lacks AX) |

> **Note:** CLT linker search path warnings (`Developer/Library/Frameworks`, `Developer/usr/lib` not found) are unchanged toolchain noise; zero Swift compiler or concurrency warnings remain.

## Targets (from `WindowFlowbuild.md`)

| Metric | Target |
| :--- | :--- |
| Idle CPU (mouse still) | `< 0.1%` |
| Memory | `< 50 MB` |
| Added switch latency (P95) | `< 50 ms` |
| Accidental switches | None during drags, open menus, or active typing |

## Runtime Measurements (Before vs. After)

> All live GUI, Accessibility, and `windowflow-probe --trials 40` measurements require user execution outside the sandbox because this environment lacks Accessibility trust and GUI interaction access. No estimated values are recorded.

| Metric | Baseline (Pre-Optimization) | Post-Optimization (`dist/WindowFlow.app`) | Change | How Measured |
| :--- | :--- | :--- | :--- | :--- |
| Idle CPU — active (5 min, mouse still) | Pending (needs manual run) | Pending (needs manual run) | — | `top -l 2 -s 300 -pid "$PID" -stats pid,command,cpu,mem,idlew,power` |
| Idle wakeups — active (5 min, mouse still) | Pending (needs manual run) | Pending (needs manual run) | — | Same `top` command (`idlew` column) or Activity Monitor "Idle Wake Ups" |
| Idle CPU — paused 1 hr (5 min, mouse still) | Pending (needs manual run) | Pending (needs manual run) | — | Same after menu bar → Pause for 1 Hour |
| Idle wakeups — paused 1 hr (5 min, mouse still) | Pending (needs manual run) | Pending (needs manual run) | — | Same after menu bar → Pause for 1 Hour |
| CPU during rapid pointer movement (10 s) | Pending (needs manual run) | Pending (needs manual run) | — | `top -l 11 -s 1 -pid "$PID" -stats pid,command,cpu,mem,idlew` while sweeping cursor |
| Memory before opening Settings | Pending (needs manual run) | Pending (needs manual run) | — | `footprint "$PID"` or Activity Monitor → Memory |
| Memory with Settings → Inspector open | Pending (needs manual run) | Pending (needs manual run) | — | Same, after generating decisions in Inspector |
| Memory after closing Settings (wait 10 s) | Pending (needs manual run) | Pending (needs manual run) | — | Same, after closing Settings window |
| Probe latency P50 (`windowflow-probe --trials 40`) | Pending (needs AX permission) | Pending (needs AX permission) | — | `swift run windowflow-probe --trials 40` |
| Probe latency P95 (`windowflow-probe --trials 40`) | Pending (needs AX permission) | Pending (needs AX permission) | — | `swift run windowflow-probe --trials 40` |
| Probe success rate (`windowflow-probe --trials 40`) | Pending (needs AX permission) | Pending (needs AX permission) | — | `swift run windowflow-probe --trials 40` |

## Measurement Commands (run outside sandbox with GUI & Accessibility)

First quit any running WindowFlow and launch the freshly packaged `dist/WindowFlow.app` (re-enable Accessibility for it once because ad-hoc signing changed the `cdhash`):

```bash
open dist/WindowFlow.app
```

### 1. Stage 0 Reliability & Latency Probe
Ensure your terminal has **System Settings → Privacy & Security → Accessibility** enabled, with 2–4 regular apps open:

```bash
swift run windowflow-probe --trials 40
```

### 2. Idle CPU, Wakeups & Memory

```bash
PID=$(pgrep -x WindowFlow)
echo "PID: $PID"
ps -o pid,rss,vsz,%cpu,comm -p "$PID"
# Active idle (5 minutes, do not move pointer or type)
top -l 2 -s 300 -pid "$PID" -stats pid,command,cpu,mem,idlew,power
```

Repeat after clicking **Pause for 1 Hour** in the menu bar.

### 3. Rapid Pointer Movement CPU (10 s)

```bash
PID=$(pgrep -x WindowFlow)
top -l 11 -s 1 -pid "$PID" -stats pid,command,cpu,mem,idlew
```

### 4. Memory Before / During / After Settings

```bash
PID=$(pgrep -x WindowFlow)
footprint "$PID"   # run: 1) before opening Settings, 2) with Inspector open & populated, 3) 10 s after closing
```

## Accessibility Permission Stability Across Rebuilds

Verified via `codesign -d -r- dist/WindowFlow.app`:

```text
# designated => cdhash H"c891d44d30f78b0b8d5843c46e644f50e4fabe9c"
```

Because `scripts/release.sh` uses ad-hoc signing (`--sign -`), macOS pins TCC Accessibility trust to the exact binary `cdhash`. **Every rebuild produces a new `cdhash` and resets Accessibility permission.** To keep permission stable locally, create a trusted self-signed Code Signing certificate in Keychain Access (e.g., `WindowFlow Local Dev`) and sign with `--sign "WindowFlow Local Dev"` instead of `--sign -` (or use an Apple Developer ID certificate for distribution).
