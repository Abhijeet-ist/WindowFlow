#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="WindowFlow"
BUILD_CONFIG="release"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
TESTING_PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
SKIP_TESTS=false
ARCH="$(uname -m)"

for arg in "$@"; do
    case "$arg" in
        --skip-tests)
            SKIP_TESTS=true
            ;;
        --debug)
            BUILD_CONFIG="debug"
            ;;
        --release)
            BUILD_CONFIG="release"
            ;;
        -h|--help)
            echo "Usage: ./scripts/package-release.sh [--release|--debug] [--skip-tests]"
            echo "  Builds $APP_NAME.app and packages both .zip and drag-to-Applications .dmg artifacts in dist/."
            echo "  Optional env: CODESIGN_IDENTITY='Developer ID Application: ...'"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

if [ "$SKIP_TESTS" = false ]; then
    echo "==> [1/5] Running unit tests..."
    if [ -f "$TESTING_PLUGIN" ]; then
        swift test --package-path "$ROOT_DIR" -Xswiftc -load-plugin-library -Xswiftc "$TESTING_PLUGIN"
    else
        swift test --package-path "$ROOT_DIR"
    fi
else
    echo "==> [1/5] Skipping unit tests (--skip-tests)"
fi

echo "==> [2/5] Building and packaging $APP_NAME.app ($BUILD_CONFIG)..."
"$ROOT_DIR/scripts/build-app.sh" "$BUILD_CONFIG"

if [ ! -d "$APP_BUNDLE" ]; then
    echo "Error: expected bundle at $APP_BUNDLE" >&2
    exit 1
fi

VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP_BUNDLE/Contents/Info.plist")"
ARTIFACT_BASE="$APP_NAME-$VERSION-$ARCH"
ZIP_PATH="$DIST_DIR/$ARTIFACT_BASE.zip"
DMG_PATH="$DIST_DIR/$ARTIFACT_BASE.dmg"
SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

SIGN_ID="${CODESIGN_IDENTITY:--}"
echo "==> [3/5] Signing $APP_NAME.app (identity: $SIGN_ID)..."
if [ "$SIGN_ID" = "-" ]; then
    codesign --force --deep --sign - --identifier com.windowflow.app "$APP_BUNDLE"
else
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP_BUNDLE"
fi

echo "==> [4/5] Creating ZIP and DMG artifacts..."
rm -f "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"

# Create ZIP using ditto so macOS bundle metadata, permissions, and signature stay intact
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# Stage drag-to-Applications DMG contents in a temporary directory
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/windowflow-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

ditto "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/Install Guide.txt" <<'TXT'
WindowFlow — Quick Install
==========================

1. Drag WindowFlow.app onto the Applications shortcut in this window.
2. Open WindowFlow from /Applications (or Spotlight).
   - It starts quietly in the menu bar with no Dock icon.
   - Single-click the menu bar icon to toggle On/Off.
   - Double-click (or right-click) to open the menu, Settings, and Inspector.
3. Grant Accessibility access when prompted:
   System Settings -> Privacy & Security -> Accessibility -> enable WindowFlow.

Unsigned / ad-hoc build note (macOS Gatekeeper)
-----------------------------------------------
If macOS blocks the first launch with "cannot be opened" or "unverified developer":
  - Open System Settings -> Privacy & Security and click "Open Anyway", OR
  - Run in Terminal:
      xattr -dr com.apple.quarantine /Applications/WindowFlow.app
TXT

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "==> [5/5] Writing SHA-256 checksums..."
(
    cd "$DIST_DIR"
    shasum -a 256 "$ARTIFACT_BASE.zip" "$ARTIFACT_BASE.dmg" > "$SUMS_PATH"
)

echo ""
echo "Release artifacts ready in $DIST_DIR:"
ls -lh "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"
echo ""
echo "To publish to GitHub Releases:"
echo "  git tag v$VERSION && git push origin v$VERSION"
echo "  gh release create v$VERSION \\"
echo "    \"$DMG_PATH\" \\"
echo "    \"$ZIP_PATH\" \\"
echo "    \"$SUMS_PATH\" \\"
echo "    --title \"WindowFlow v$VERSION\" \\"
echo "    --generate-notes"
