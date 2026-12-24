# Privacy & Accessibility Policy

**Short version:** WindowFlow runs 100% on your Mac. It never records keystrokes, never inspects clipboard content, never makes network requests, and never collects analytics or telemetry.

You can verify every claim below directly in the open-source code under [`Sources/`](Sources/).

---

## What WindowFlow Does **Not** Do

- **No network access:** WindowFlow contains no networking layer (`URLSession`, `CFNetwork`, `Network`), analytics SDK, crash reporter, or update checker.
- **No keystroke logging:** Key characters, key codes, and text input are never read, stored, or logged.
- **No screen recording:** WindowFlow never captures screenshots or pixel content.
- **No clipboard reading:** It only writes to the clipboard when you explicitly click **Settings → Inspector → Copy Report**.
- **No private macOS APIs:** Built exclusively on AppKit, SwiftUI, ApplicationServices (`AXUIElement`), CoreGraphics, and `SMAppService`.

---

## Why Accessibility Permission Is Required

macOS restricts cross-app window inspection and raising behind **System Settings → Privacy & Security → Accessibility**. WindowFlow requests this permission with the usage description:

> _"WindowFlow needs Accessibility access to identify the window under your pointer and raise it when you hover over it."_

With Accessibility access, WindowFlow can:
1. Identify which app and window sit beneath the pointer.
2. Check whether menus, sheets, dialogs, Spotlight, Mission Control, or full-screen mode are active (for safety guards).
3. Raise the hovered window using `AXRaise` and verify that activation succeeded.

Without Accessibility access, WindowFlow stays idle, switches its menu bar icon to a warning triangle (`⚠`), and pauses all monitoring automatically.

### Re-approving Permission After Rebuilds
Prebuilt and local builds of WindowFlow are currently **ad-hoc signed** (`--sign -`). macOS pins Accessibility trust to a binary's exact code-hash (`cdhash`), so updating to a new build may require toggling **WindowFlow** off and back on once in **System Settings → Privacy & Security → Accessibility**.

---

## How Each Data Source Is Handled

| Source | File | What Is Read | Stored? |
| :--- | :--- | :--- | :--- |
| Pointer position | `InputMonitor.swift` | Screen coordinates (`NSEvent.mouseLocation`) while monitoring is active | Never stored |
| Typing guard | `InputMonitor.swift` | **Only** the monotonic timestamp (`ProcessInfo.processInfo.systemUptime`) of `.keyDown` events (monitor unregistered when typing guard is off) | Last timestamp in memory only |
| Mouse button & modifier keys | `InputMonitor.swift` | Live button/modifier flags (`NSEvent.pressedMouseButtons`, `CGEventSource.flagsState`) | Never stored |
| Active app & window | `WindowService.swift` | PID, bundle ID, app name, bounds, window title (fetched lazily only while Inspector is open) | Last 250 decisions in memory only |
| Decision log | `DecisionLog.swift` | Timestamp, outcome, reason, app/window metadata, latency | **In-memory ring buffer only** (250 entries; cleared on quit or **Clear**) |
| Settings & rules | `SettingsStore.swift` | Enabled state, delay, thresholds, guard toggles, per-app rules | Local JSON file (below) |

---

## Local Data Location & Removal

WindowFlow stores all persistent configuration in a single human-readable JSON file:

```text
~/Library/Application Support/WindowFlow/settings.json
```

To completely remove WindowFlow and its data:
1. Quit WindowFlow (`Cmd-Q` from the menu bar menu).
2. Remove `/Applications/WindowFlow.app`.
3. Optionally delete `~/Library/Application Support/WindowFlow/`.
4. Remove **WindowFlow** from **System Settings → Privacy & Security → Accessibility**.

---

## Contact

If you spot a privacy or security issue, please follow [`SECURITY.md`](.github/SECURITY.md) rather than posting sensitive details publicly.
