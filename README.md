<div align="center">

<img src="Resources/AppIcon.png" width="128" height="128" alt="WindowFlow app icon" />

# WindowFlow

**Hover-to-focus for macOS — without the accidental window switches.**

A lightweight, native menu bar utility built with Swift 6, SwiftUI, and AppKit that raises and focuses the window under your pointer only when you actually mean it.

<p>
  <img src="https://img.shields.io/badge/macOS-14%2B%20(Sonoma%2B)-1e1b4b?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-6.0-4f46e5?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/version-0.2.0-7c3aed?style=flat-square" alt="Version 0.2.0" />
  <img src="https://img.shields.io/badge/privacy-local--only-059669?style=flat-square" alt="Privacy: Local-Only" />
  <img src="https://img.shields.io/badge/APIs-public%20only-334155?style=flat-square" alt="Public APIs only" />
  <img src="https://img.shields.io/badge/license-GPL--3.0-2563eb?style=flat-square" alt="License: GPL-3.0" />
</p>

<p>
  <a href="https://abhijeet-ist.github.io/WindowFlow/">Homepage</a> ·
  <a href="#2-screenshots--application-preview">Preview</a> ·
  <a href="#3-main-features">Features</a> ·
  <a href="#5-download--installation">Install</a> ·
  <a href="PRIVACY.md">Privacy</a> ·
  <a href="ROADMAP.md">Roadmap</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

</div>

---

## 1. WindowFlow Introduction

Most hover-to-focus tools switch windows the moment your cursor brushes past them — interrupting typing, closing open menus, fighting drags, or undoing `Cmd-Tab`.

**WindowFlow** takes a different approach: every pointer movement passes through a deterministic **7-step decision engine** backed by three safety guards (typing, menu/overlay, and drag), keyboard-switch protection, per-app rules, and a live **Why-Didn't-It-Switch Inspector** that explains every single switch, skip, and failure.

- **Native & lightweight** — Runs quietly as a menu bar accessory app (`.accessory` activation policy) with no Dock icon.
- **Public APIs only** — Built exclusively with AppKit, SwiftUI, Accessibility (`AXUIElement`), CoreGraphics, and `SMAppService`.
- **Self-explaining** — Every skipped or failed switch logs a clear human-readable reason right inside Settings.

---

## <img src="docs/images/icons/preview.svg" width="22" height="22" align="absmiddle" alt="" /> 2. Screenshots & Application Preview

> _Stylized Liquid Glass concept previews inspired by WindowFlow's real SwiftUI views and menu bar template icons in `Sources/WindowFlowApp/`. Replace them with live macOS screenshots once you tag a release._

### Hover-to-Focus Overview

<p align="center">
  <img src="docs/images/preview-overview.jpg" width="900" alt="WindowFlow hover-to-focus Liquid Glass preview" />
</p>

### Menu Bar States & Controls

<p align="center">
  <img src="docs/images/preview-menubar-states.jpg" width="900" alt="WindowFlow menu bar icon states: active, paused, and needs permission" />
</p>

| Interaction | Action |
| :--- | :--- |
| **Single left-click** | Toggle WindowFlow **On / Off** (or open Accessibility Settings if permission is missing) |
| **Double left-click** | Open the dropdown menu |
| **Right-click / Control-click** | Open the dropdown menu (Pause for 1 hour, Exclude/Allow frontmost app, Settings & Inspector, Quit) |

### Settings & Live Inspector (`SettingsView`)

<p align="center">
  <img src="docs/images/preview-settings-inspector.jpg" width="900" alt="WindowFlow Settings Inspector tab Liquid Glass preview" />
</p>

### First-Run Setup & Presets (`OnboardingView`)

<p align="center">
  <img src="docs/images/preview-onboarding.jpg" width="900" alt="WindowFlow three-step onboarding Liquid Glass preview" />
</p>

---

## <img src="docs/images/icons/sparkles.svg" width="22" height="22" align="absmiddle" alt="" /> 3. Main Features

| Feature | Description |
| :--- | :--- |
| **Hover to Raise & Focus** | Raises and activates the window under your pointer after a configurable dwell delay and movement threshold (`3.0 pt` default). |
| **Typing Guard** | Blocks switching while you're actively typing using a quiet window (`500 ms` default; adjustable `100–1500 ms`). |
| **Menu, Dialog & System Guard** | Pauses switching while menus, popups, dialogs/sheets, Spotlight, or Mission Control are open. |
| **Drag Guard** | Never switches windows while a mouse button is held down or dragging. |
| **Cmd-Tab Protection** | Respects keyboard app switches and won't pull focus back until your pointer enters another window. |
| **Full-Screen Pause** | Optionally pauses hover switching whenever the frontmost app is full screen (enabled by default). |
| **Hold-to-Pause Modifier** | Hold a configurable modifier key (`Option ⌥` by default, or `Control`, `Shift`, `Command`, or `None`) to temporarily suppress switching. |
| **Liquid Glass UI (`v0.2.0`)** | Adaptive Light/Dark translucent Control-Center-style UI with sliding capsule tabs (`Cmd-1`–`Cmd-4`), glowing custom sliders with calibrated ruler grooves, and full Reduce Transparency / Reduce Motion / Increase Contrast support. |
| **Per-App Rules** | Exclude apps or assign custom per-app hover delays (`0–1000 ms`) — search by name or bundle ID, add rules in seconds via **Pick App by Pointing** or the menu bar, with cached app icons. |
| **Why-Didn't-It-Switch Inspector** | Live filterable log (Switched / Skipped / Waiting / Failed) with always-visible KPI tiles, P95 added latency metrics, and a one-click **Copy Report** button. |
| **Menu Bar Controls** | Pause for 1 hour, toggle on/off, quick-exclude the active app, and optional **Launch at Login** via `SMAppService`. |

### Built-In Delay Presets

| Preset | Hover Delay | Typing Quiet Time | Best For |
| :--- | :---: | :---: | :--- |
| **Instant** | `40 ms` | `350 ms` | Snappy, rapid switching |
| **Balanced** _(default)_ | `100 ms` | `500 ms` | Everyday work with minimal misfires |
| **Calm** | `220 ms` | `750 ms` | Extra protection against accidental sweeps |

### How the Decision Engine Works

<p align="center">
  <img src="docs/images/architecture-flow.jpg" width="900" alt="WindowFlow 7-step decision engine flow diagram" />
</p>

All window inspection and raising runs on a dedicated background serial queue (`com.windowflow.window-service`) with a `0.15s` Accessibility messaging timeout so a hung app never freezes WindowFlow. Each dwell evaluation runs in three stages (**Local → CoreGraphics → Accessibility**) so disabled guards, drags, typing, exclusions, and system surfaces short-circuit before making unnecessary cross-process Accessibility calls. Window titles and Inspector snapshots are fetched/published lazily while the Inspector is visible.

---

## <img src="docs/images/icons/mac.svg" width="22" height="22" align="absmiddle" alt="" /> 4. Supported macOS Versions

| Requirement | Supported |
| :--- | :--- |
| **Minimum macOS** | macOS 14.0 (Sonoma) or later |
| **Architecture** | Built locally with SwiftPM for your Mac's native architecture (Apple Silicon / Intel) |
| **Toolchain (building from source)** | Swift 6.0+ (Xcode or Apple Command Line Tools) |
| **System Frameworks** | AppKit, SwiftUI, ApplicationServices (Accessibility), CoreGraphics, ServiceManagement |

> macOS 14+ is targeted to keep a single, consistent window-activation behavior (`NSRunningApplication.activate()` paired with `AXRaise` and verification).

---

## <img src="docs/images/icons/download.svg" width="22" height="22" align="absmiddle" alt="" /> 5. Download & Installation

> **Latest release:** [**WindowFlow v0.2.0 — Liquid Glass Edition**](https://github.com/Abhijeet-ist/WindowFlow/releases/tag/v0.2.0) · [Project Homepage](https://abhijeet-ist.github.io/WindowFlow/) · [All Releases](https://github.com/Abhijeet-ist/WindowFlow/releases)

### Option A: Install via Homebrew (Apple Silicon)

```bash
brew install --cask abhijeet-ist/tap/windowflow
```

Or add the tap first:

```bash
brew tap Abhijeet-ist/tap
brew install --cask windowflow
```

**Update:**

```bash
brew update && brew upgrade --cask windowflow
```

**After installing:**
1. Open **WindowFlow** from `/Applications` (or Spotlight).
2. Because builds are ad-hoc signed and not notarized, if macOS Gatekeeper blocks the first launch, open **System Settings → Privacy & Security → Open Anyway** or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/WindowFlow.app
   ```
3. Grant Accessibility access in **System Settings → Privacy & Security → Accessibility → WindowFlow**.

> Tap repository: [Abhijeet-ist/homebrew-tap](https://github.com/Abhijeet-ist/homebrew-tap)

### Option B: Download Prebuilt Release (Apple Silicon)

1. Download **`WindowFlow-0.2.0-arm64.dmg`** (or `.zip`) from the [v0.2.0 release page](https://github.com/Abhijeet-ist/WindowFlow/releases/tag/v0.2.0).
2. Drag **WindowFlow.app** into `/Applications` and launch it.
3. Because builds are ad-hoc signed, if macOS Gatekeeper warns on first launch, open **System Settings → Privacy & Security → Open Anyway** or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/WindowFlow.app
   ```
4. Download `SHA256SUMS.txt` from the release and verify the artifact you chose:
   ```bash
   artifact="WindowFlow-0.2.0-arm64.dmg" # use .zip if you downloaded the ZIP
   curl -LO https://github.com/Abhijeet-ist/WindowFlow/releases/download/v0.2.0/SHA256SUMS.txt
   grep "$artifact" SHA256SUMS.txt | shasum -a 256 -c -
   ```

### Option C: Quick Install from Source into `/Applications`

Clone the repository and run the release script:

```bash
git clone https://github.com/Abhijeet-ist/WindowFlow.git
cd WindowFlow
./scripts/release.sh
```

What `./scripts/release.sh` does:
1. Runs the unit test suite (`swift test`).
2. Builds and packages `dist/WindowFlow.app` (release configuration).
3. Applies an ad-hoc code signature with stable bundle identifier `com.windowflow.app`.
4. Stops any running `WindowFlow` process, installs the app to `/Applications/WindowFlow.app`, and launches it.

**Script options:**
- `--debug` — Build a debug bundle instead of release.
- `--no-open` — Build, test, and install without launching afterward.
- `-h` / `--help` — Print usage information.

If your user account does not have write access to `/Applications` (or the existing bundle is root-owned), the script automatically uses `sudo` for the install step and prompts for your administrator password. If a running `WindowFlow` process does not exit after being asked to stop, the script aborts without replacing the bundle.

> **First launch tip:** Since local builds are ad-hoc signed, you can re-approve Accessibility access after rebuilding if macOS resets trust for the binary. Also note that Launch at Login (`SMAppService`) requires running the packaged `WindowFlow.app` bundle rather than a raw binary.

---

## <img src="docs/images/icons/accessibility.svg" width="22" height="22" align="absmiddle" alt="" /> 6. Accessibility Permission

WindowFlow requests macOS Accessibility access with the following purpose:

> _"WindowFlow needs Accessibility access to identify the window under your pointer and raise it when you hover over it."_

### Why it's needed
macOS sandboxes window inspection and raising across apps. Without Accessibility permission, WindowFlow cannot:
- Determine which app and window sit beneath the mouse cursor.
- Detect open menus, dialogs, or full-screen window state accurately.
- Send `AXRaise` to bring a hovered window to the front.

### How to grant access
1. Launch WindowFlow from `/Applications/WindowFlow.app`.
2. Click the menu bar icon (it displays a warning triangle `⚠` until permission is granted) or open **Settings → General → Open Settings**.
3. In **System Settings → Privacy & Security → Accessibility**, toggle **WindowFlow** on.
4. WindowFlow detects the change automatically and begins monitoring — no restart needed.

If permission is later revoked, WindowFlow stops monitoring on the next app switch, dwell check, wake, or menu open, switches its menu bar icon to the warning triangle, and offers a one-click jump back to System Settings. Once trusted, permission polling stops until trust is lost again.

---

## <img src="docs/images/icons/shield.svg" width="22" height="22" align="absmiddle" alt="" /> 7. Privacy & Security

WindowFlow is designed to stay completely local to your Mac. See **[PRIVACY.md](PRIVACY.md)** for the full data-source table and removal guide.

- **No keystroke recording** — When the typing guard is enabled, `InputMonitor` registers a global `.keyDown` monitor strictly to store the **timestamp** of your last keypress (unregistered whenever the typing guard is turned off). Mouse button and pause modifier state are queried live without background monitors. Key characters and clipboard contents are never read, stored, or logged.
- **No analytics, telemetry, or network calls** — Nothing leaves your Mac. WindowFlow contains no networking layer or tracking SDKs.
- **Local settings storage** — Configuration and per-app rules are saved as a single versioned, human-readable JSON file (debounced off the main thread on a serial I/O queue and flushed on quit) at:
  ```text
  ~/Library/Application Support/WindowFlow/settings.json
  ```
- **In-memory Inspector log** — The Inspector keeps only the most recent 250 decisions in an O(1) in-memory ring buffer (`DecisionLog`). Nothing is written to disk unless you click **Copy Report** yourself.
- **Public APIs only** — No private macOS frameworks, no kernel extensions, and no SIP changes required.
- **Transparent local signing** — `scripts/release.sh` ad-hoc signs builds with the identifier `com.windowflow.app` to preserve a valid local code seal.

---

## <img src="docs/images/icons/terminal.svg" width="22" height="22" align="absmiddle" alt="" /> 8. Building from Source

### Project Architecture

| Target | Path | Purpose |
| :--- | :--- | :--- |
| **`WindowFlowCore`** | `Sources/WindowFlowCore/` | Pure Swift decision engine, settings schema, decision log, and atomic JSON persistence. Zero AppKit/AX imports. |
| **`WindowFlowMac`** | `Sources/WindowFlowMac/` | `WindowService` (AX/CG on background serial queue), `InputMonitor` (`NSEvent` + `NSWorkspace`), and `AppCoordinator`. |
| **`WindowFlowApp`** | `Sources/WindowFlowApp/` | Menu bar extra (`StatusBarController`), onboarding (`OnboardingView`), and Settings/Inspector (`SettingsView`). |
| **`windowflow-probe`** | `Sources/WindowFlowProbe/` | Stage 0 CLI probe to measure raise-and-activate success rate and latency across open apps. |
| **`WindowFlowCoreTests`** | `Tests/WindowFlowCoreTests/` | Unit tests covering the decision engine and guards. |

### 1. Run Unit Tests

```bash
swift test
```

> **Command Line Tools (without full Xcode):** If Swift reports `plugin for module 'TestingMacros' not found`, load the plugin explicitly:
> ```bash
> swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
> ```

### 2. Run the Reliability Probe (`windowflow-probe`)

Grant Accessibility access to your terminal in **System Settings → Privacy & Security → Accessibility**, then run:

```bash
# List candidate apps without switching
swift run windowflow-probe --list

# Measure raise-and-activate reliability across 40 trials
swift run windowflow-probe --trials 40
```

### 3. Build & Package Only

To package `dist/WindowFlow.app` without running tests or copying to `/Applications`:

```bash
./scripts/build-app.sh release   # or: debug
open dist/WindowFlow.app
```

---

## <img src="docs/images/icons/contribute.svg" width="22" height="22" align="absmiddle" alt="" /> 9. Contributing & Reporting Issues

Contributions, bug reports, and ideas are welcome! Read **[CONTRIBUTING.md](CONTRIBUTING.md)** for setup, architectural rules, commit style, and the release checklist.

- **[Accidental / Missed Switch Report](https://github.com/Abhijeet-ist/WindowFlow/issues/new?template=accidental_switch.yml)** — Paste **Settings → Inspector → Copy Report** so we can diagnose it quickly.
- **[Bug Report](https://github.com/Abhijeet-ist/WindowFlow/issues/new?template=bug_report.yml)** — Crashes, UI glitches, or permission issues.
- **[Feature Request](https://github.com/Abhijeet-ist/WindowFlow/issues/new?template=feature_request.yml)** — Ideas and workflow improvements.
- **[Security Policy](.github/SECURITY.md)** — Private reporting for security or privacy concerns.

---

## <img src="docs/images/icons/roadmap.svg" width="22" height="22" align="absmiddle" alt="" /> 10. Roadmap, Changelog & Known Limitations

- **[Full Roadmap → `ROADMAP.md`](ROADMAP.md)**
- **[Full Changelog → `CHANGELOG.md`](CHANGELOG.md)**
- **[Privacy & Accessibility Policy → `PRIVACY.md`](PRIVACY.md)**

### Summary Roadmap

| Version | Status | Highlights |
| :--- | :--- | :--- |
| **`v0.1.0`** | Shipped | Core 7-step decision engine, 3 safety guards, Cmd-Tab protection, per-app rules, Inspector, onboarding, `windowflow-probe` |
| **`v0.2.0`** | Latest | Liquid Glass UI redesign, sliding tabs, glowing calibrated sliders, Apps search & icons, KPI Inspector, first-launch Onboarding |
| **`v0.3.0`** | Planned | Live desktop screenshots, cross-app benchmarks, CI workflow, and distribution polish |
| **`v1.0.0`** | Planned | Public stable milestone with validated reliability & latency targets |
| **`v1.1` / `v2.0`** | Future | Window-level rules, profiles, per-display config, adaptive delay nudges, global shortcuts, CLI |

### Known Limitations & Intentional Non-Goals

- **No notarized binary yet** — Builds are currently compiled locally and ad-hoc signed. Public signed/notarized `.dmg` releases require an Apple Developer account.
- **macOS activation restrictions** — macOS does not strictly guarantee that `NSRunningApplication.activate()` succeeds from a background app; WindowFlow verifies the frontmost app after each attempt and logs any unconfirmed switch in the Inspector.
- **Non-standard app windows** — Some cross-platform apps (e.g., certain Java, Electron, or custom overlay windows) may expose incomplete Accessibility data. Use **Per-App Rules** to exclude them if needed.
- **Permission re-approval on rebuild** — Rebuilding an ad-hoc signed app can invalidate macOS Accessibility trust for that binary until re-granted.
- **Out of scope by design** — Focus-without-raising (requires private APIs), window tiling, and hover focus for internal panes inside a single app are intentionally left out.

---

## License

WindowFlow is licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [LICENSE](LICENSE) for the full license text.

---

<div align="center">
  <sub>Built natively for macOS 14+ with Swift 6, SwiftUI, and AppKit.</sub>
</div>
