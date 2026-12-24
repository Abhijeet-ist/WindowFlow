# Contributing to WindowFlow

Thank you for helping make WindowFlow calmer, faster, and more reliable!

---

## Ways to Contribute

- **Report accidental or missed switches** using the [Accidental / Missed Switch](https://github.com/Abhijeet-ist/WindowFlow/issues/new?template=accidental_switch.yml) template (attach **Settings → Inspector → Copy Report**).
- **Report bugs or crashes** with the [Bug Report](https://github.com/Abhijeet-ist/WindowFlow/issues/new?template=bug_report.yml) template.
- **Suggest features** with the [Feature Request](https://github.com/Abhijeet-ist/WindowFlow/issues/new?template=feature_request.yml) template.
- **Share real screenshots or benchmark results** from `windowflow-probe --trials 40`.
- **Submit pull requests** for fixes, docs, tests, or roadmap items.

---

## Development Setup

- **macOS:** 14.0+ (Sonoma or later)
- **Toolchain:** Swift 6.0+ (Xcode or Apple Command Line Tools)
- **Dependencies:** Zero third-party dependencies

```bash
git clone https://github.com/Abhijeet-ist/WindowFlow.git
cd WindowFlow
swift build
```

### Running Unit Tests

```bash
swift test
```

> **If using Command Line Tools (without full Xcode):** If Swift reports `plugin for module 'TestingMacros' not found`, load the plugin explicitly:
> ```bash
> swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
> ```

### Packaging & Running Locally

```bash
./scripts/build-app.sh release
open dist/WindowFlow.app
```

For full test + build + sign + install to `/Applications`:

```bash
./scripts/release.sh --release
```

---

## Architectural Guardrails

Please keep these principles intact in every PR:

1. **Keep `WindowFlowCore` pure** — `Sources/WindowFlowCore/` may import `Foundation` only (no `AppKit`, `SwiftUI`, `ApplicationServices`, or `CoreGraphics`).
2. **Public APIs only** — No private frameworks, undocumented SPIs, or `_variant` properties.
3. **macOS 14+ compatibility** — Gate macOS 26+/27+ APIs with `#available(macOS 26.0, *)` and avoid `@State` macros in views so Command Line Tools builds continue to pass.
4. **Accessibility & zero idle overhead** — Respect `accessibilityReduceTransparency`, `accessibilityReduceMotion`, and `colorSchemeContrast`. Do not add `TimelineView`, polling timers, or looping decorative animations.
5. **Privacy first** — Never log keystrokes, clipboard contents, or add network/telemetry calls.

---

## Commit & Pull Request Guidelines

- Branch from `main` using descriptive names (e.g., `feat/window-rules`, `fix/popup-guard`, `docs/screenshots`).
- Use [Conventional Commits](https://www.conventionalcommits.org/): `feat:`, `fix:`, `ui:`, `docs:`, `test:`, `refactor:`, `chore:`.
- Keep PRs focused and include:
  - What changed and why
  - Build and test results (`swift build`, `swift test`, `swift build -c release`)
  - Screenshots for any UI change (Light & Dark where applicable)
- One change per PR makes review fast and easy.

---

## Release Checklist (Maintainers)

1. Update `CFBundleShortVersionString` and `CFBundleVersion` in `scripts/build-app.sh`.
2. Update version references in `README.md`, `ROADMAP.md`, and `CHANGELOG.md`.
3. Merge PR to `main`, pull latest `main`.
4. Run `./scripts/package-release.sh --release` to test, sign, and produce `dist/WindowFlow-<version>-arm64.{dmg,zip}` and `dist/SHA256SUMS.txt`.
5. Tag and push:
   ```bash
   git tag -a v<version> -m "WindowFlow v<version> — <title>"
   git push origin v<version>
   ```
6. Publish via `gh release create v<version> dist/WindowFlow-<version>-arm64.dmg dist/WindowFlow-<version>-arm64.zip dist/SHA256SUMS.txt --title "WindowFlow v<version> — <title>" --notes-file dist/RELEASE_NOTES_v<version>.md`.
