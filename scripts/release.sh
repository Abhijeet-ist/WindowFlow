#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="WindowFlow"
BUILD_CONFIG="release"
INSTALL_PATH="/Applications/$APP_NAME.app"
DIST_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
OPEN_AFTER=true
TESTING_PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"

for arg in "$@"; do
    case "$arg" in
        --debug)
            BUILD_CONFIG="debug"
            ;;
        --release)
            BUILD_CONFIG="release"
            ;;
        --no-open)
            OPEN_AFTER=false
            ;;
        -h|--help)
            echo "Usage: ./scripts/release.sh [--release|--debug] [--no-open]"
            echo "  Runs unit tests, builds & packages $APP_NAME.app, installs it to /Applications, and launches it."
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

echo "==> [1/4] Running unit tests..."
if [ -f "$TESTING_PLUGIN" ]; then
    swift test --package-path "$ROOT_DIR" -Xswiftc -load-plugin-library -Xswiftc "$TESTING_PLUGIN"
else
    swift test --package-path "$ROOT_DIR"
fi

echo "==> [2/4] Building and packaging $APP_NAME.app ($BUILD_CONFIG)..."
"$ROOT_DIR/scripts/build-app.sh" "$BUILD_CONFIG"

if [ ! -d "$DIST_BUNDLE" ]; then
    echo "Error: expected bundle at $DIST_BUNDLE" >&2
    exit 1
fi

# Ad-hoc sign with a stable bundle identifier so macOS keeps a valid local code seal
if command -v codesign >/dev/null 2>&1; then
    echo "==> Applying ad-hoc code signature..."
    codesign --force --deep --sign - --identifier com.windowflow.app "$DIST_BUNDLE"
fi

echo "==> [3/4] Installing to $INSTALL_PATH..."
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    echo "Stopping running $APP_NAME..."
    pkill -x "$APP_NAME" || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if ! pgrep -x "$APP_NAME" >/dev/null 2>&1; then
            break
        fi
        sleep 0.2
    done
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        echo "Error: $APP_NAME did not stop; refusing to replace $INSTALL_PATH." >&2
        echo "Quit $APP_NAME manually and rerun this script." >&2
        exit 1
    fi
fi

INSTALL_DIR="$(dirname "$INSTALL_PATH")"
NEED_SUDO=false
if [ ! -w "$INSTALL_DIR" ] || { [ -e "$INSTALL_PATH" ] && [ ! -w "$INSTALL_PATH" ]; }; then
    echo "Administrator privileges are required to install into $INSTALL_PATH (you may be prompted for your password)."
    NEED_SUDO=true
fi

run_install_cmd() {
    if [ "$NEED_SUDO" = true ]; then
        sudo "$@"
    else
        "$@"
    fi
}

run_install_cmd rm -rf "$INSTALL_PATH"
run_install_cmd ditto "$DIST_BUNDLE" "$INSTALL_PATH"
run_install_cmd touch "$INSTALL_PATH"

echo "==> [4/4] Installed $APP_NAME ($BUILD_CONFIG) at: $INSTALL_PATH"
if [ "$OPEN_AFTER" = true ]; then
    echo "Launching $INSTALL_PATH..."
    open "$INSTALL_PATH"
else
    echo "Skipping launch (--no-open). Launch with: open \"$INSTALL_PATH\""
fi
