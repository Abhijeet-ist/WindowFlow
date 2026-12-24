# WindowFlow

Hover-to-focus for macOS (14+) designed to avoid accidental switches using three guards (typing, menu/popup/Spotlight/Mission Control, and drag), Cmd-Tab protection, per-app rules, and a live Why-Didn’t-It-Switch Inspector.

Built with Swift 6, SwiftUI, AppKit, and public Accessibility/CoreGraphics APIs only.

## Architecture

- **`WindowFlowCore`** (`Sources/WindowFlowCore/`) — Pure Swift decision engine, settings schema, decision log, and atomic JSON persistence (`~/Library/Application Support/WindowFlow/settings.json`). Zero macOS UI/AX imports so every check is unit-tested deterministically.
- **`WindowFlowMac`** (`Sources/WindowFlowMac/`) — `WindowService` (dedicated background serial queue, short AX messaging timeout, `AXRaise` + `activate()` with verification loop), `InputMonitor` (`NSEvent` global monitors + `NSWorkspace` activation observer; stores only keystroke timestamps, never content), and `AppCoordinator`.
- **`WindowFlowApp`** (`Sources/WindowFlowApp/`) — Menu bar extra, first-run onboarding (Accessibility grant, two practice windows, Instant/Balanced/Calm presets), and Settings tabs (General, Apps, Guards, Inspector).
- **`windowflow-probe`** (`Sources/WindowFlowProbe/`) — Stage 0 reliability probe to measure raise-and-activate success rate and latency across open apps.

## Quick start

### 1. Run unit tests

```bash
swift test
```

> **Note (Command Line Tools without full Xcode):** If Swift reports `plugin for module 'TestingMacros' not found`, pass the plugin explicitly:
>
> ```bash
> swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
> ```

### 2. Run the Stage 0 reliability probe

Grant Accessibility access to your terminal in **System Settings → Privacy & Security → Accessibility**, then run:

```bash
swift run windowflow-probe --trials 40
```

You can inspect candidate apps without switching using `--list`.

### 3. Build, test, and install to `/Applications`

Run the release script to execute all unit tests, build and package `dist/WindowFlow.app`, install the latest version into `/Applications/WindowFlow.app`, and launch it:

```bash
./scripts/release.sh
```

Options:
- `--debug`: Build a debug bundle instead of release.
- `--no-open`: Build, test, and install without launching afterward.

If your user account does not have write access to `/Applications` (or the existing bundle is root-owned), the script automatically uses `sudo` for the install step and will prompt for your administrator password. If a running `WindowFlow` process does not exit after being asked to stop, the script aborts without replacing the bundle.

To package `dist/WindowFlow.app` only (without testing or copying to `/Applications`):

```bash
./scripts/build-app.sh release
open dist/WindowFlow.app
```
# WindowFlow
