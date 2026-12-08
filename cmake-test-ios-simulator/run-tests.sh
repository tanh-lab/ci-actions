#!/usr/bin/env bash
# Run GoogleTest .app bundles on the iOS Simulator.
#
#   run-tests.sh <build-dir>
#
# Environment:
#   IOS_TEST_MODE        launch (default) | spawn
#   IOS_TEST_JOBS        spawn mode: bundles run at once; auto (default) = the host's cores
#   IOS_TEST_BINARIES    space-separated bundle names without .app; empty = every test_*.app
#   IOS_TEST_LAUNCH_BINARIES  spawn mode: bundle names that run in launch mode all the same,
#                        alone and one after the other, once the spawned ones are done
#   IOS_SIMULATOR_UDID   device to use (ios-simulator-boot sets it); empty = first match of
#   IOS_TEST_DEVICE_FAMILY (default iPhone)
#
# launch: install the bundle and `simctl launch --console-pty` it, one bundle after the
#         other. The result is read from GoogleTest's "[  PASSED  ]" line, because the exit
#         status of `simctl launch` is not the app's.
# spawn:  run the executable inside the bundle with `simctl spawn`: no install, the exit
#         status is the test's, and several bundles run at once. The process is not a
#         launched app, and it shares the machine with the other bundles. Name a bundle in
#         IOS_TEST_LAUNCH_BINARIES when that does not suit its tests:
#         - tests that open audio devices: spawned, a second process that talks to the
#           simulator's audio server is aborted by AudioToolbox on an RPC timeout;
#         - timing tests, which are late when two other bundles load the cores.
set -uo pipefail

if [ "${1:-}" = "--one" ]; then
    # Internal: run one bundle in spawn mode. Args: <udid> <log-dir> <app> (xargs appends
    # the bundle last).
    UDID="$2"
    LOG_DIR="$3"
    APP="$4"
    NAME=$(basename "$APP" .app)
    EXE=$(/usr/libexec/PlistBuddy -c "Print CFBundleExecutable" "$APP/Info.plist" 2> /dev/null || echo "$NAME")
    START=$(date +%s)
    xcrun simctl spawn "$UDID" "$APP/$EXE" --gtest_color=no > "$LOG_DIR/$NAME.txt" 2>&1
    echo "$? $(($(date +%s) - START))" > "$LOG_DIR/$NAME.result"
    exit 0
fi

BUILD_DIR="${1:?usage: run-tests.sh <build-dir>}"
MODE="${IOS_TEST_MODE:-launch}"
JOBS="${IOS_TEST_JOBS:-auto}"
if [ "$JOBS" = "auto" ] || [ -z "$JOBS" ]; then JOBS=$(sysctl -n hw.ncpu 2> /dev/null || echo 2); fi

# ── Collect the bundles ──────────────────────────────────────────────────────
APPS=()
if [ -z "${IOS_TEST_BINARIES:-}" ]; then
    while IFS= read -r app; do APPS+=("$app"); done < <(find "$BUILD_DIR" -name "test_*.app" -type d 2> /dev/null | sort)
else
    for bin in $IOS_TEST_BINARIES; do
        app=$(find "$BUILD_DIR" -name "${bin}.app" -type d | head -n 1)
        if [ -z "$app" ]; then
            echo "::error::${bin}.app not found in $BUILD_DIR"
            exit 1
        fi
        APPS+=("$app")
    done
fi
if [ "${#APPS[@]}" -eq 0 ]; then
    echo "::error::No test .app bundles found in $BUILD_DIR"
    exit 1
fi

# ── The simulator ────────────────────────────────────────────────────────────
UDID="${IOS_SIMULATOR_UDID:-}"
if [ -z "$UDID" ]; then
    FAMILY="${IOS_TEST_DEVICE_FAMILY:-iPhone}"
    INFO=$(xcrun simctl list devices available | grep -m 1 "$FAMILY" || true)
    if [ -z "$INFO" ]; then
        echo "::error::No $FAMILY simulator is available"
        exit 1
    fi
    UDID=$(echo "$INFO" | grep -E -o '[A-F0-9-]{36}' | head -n 1)
fi
echo "simulator $UDID: waiting until it is booted"
BOOT_START=$(date +%s)
# Boots the device when nothing has started it yet, and returns when it is ready.
if ! xcrun simctl bootstatus "$UDID" -b > /dev/null 2>&1; then
    # Older Xcode: no bootstatus. Boot and let the first command wait.
    xcrun simctl boot "$UDID" 2> /dev/null || true
fi
echo "simulator ready after $(($(date +%s) - BOOT_START)) s of waiting"

FAILED=0

launch_bundle() {
    local app="$1"
    local name bundle_id
    name=$(basename "$app" .app)
    echo ""
    echo "=== $name ==="
    bundle_id=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$app/Info.plist" 2> /dev/null || echo "com.tanh.$name")
    xcrun simctl terminate "$UDID" "$bundle_id" 2> /dev/null || true
    xcrun simctl install "$UDID" "$app"
    xcrun simctl launch --console-pty "$UDID" "$bundle_id" 2>&1 | tee "/tmp/$name.txt" || true
    if ! grep -q "\[  PASSED  \]" "/tmp/$name.txt"; then
        echo "::error::$name failed"
        FAILED=1
    fi
}

if [ "$MODE" = "spawn" ]; then
    # The bundles that are launched all the same leave the spawned set.
    SPAWNED=()
    LAUNCHED=()
    for app in "${APPS[@]}"; do
        NAME=$(basename "$app" .app)
        case " ${IOS_TEST_LAUNCH_BINARIES:-} " in
            *" $NAME "*) LAUNCHED+=("$app") ;;
            *) SPAWNED+=("$app") ;;
        esac
    done
    LOG_DIR=$(mktemp -d)
    echo "spawn mode: ${#SPAWNED[@]} bundles, $JOBS at once; ${#LAUNCHED[@]} launched afterwards"
    TOTAL_START=$(date +%s)
    for app in ${SPAWNED[@]+"${SPAWNED[@]}"}; do
        # Absolute: simctl spawn resolves the path on the host.
        printf '%s\0' "$(cd "$app" && pwd)"
    done | xargs -0 -n 1 -P "$JOBS" bash "$0" --one "$UDID" "$LOG_DIR" || true
    for app in ${SPAWNED[@]+"${SPAWNED[@]}"}; do
        NAME=$(basename "$app" .app)
        if [ ! -f "$LOG_DIR/$NAME.result" ]; then
            echo "::error::$NAME did not run"
            FAILED=1
            continue
        fi
        read -r RC SECONDS_TAKEN < "$LOG_DIR/$NAME.result"
        echo "::group::$NAME (exit $RC, ${SECONDS_TAKEN} s)"
        cat "$LOG_DIR/$NAME.txt"
        echo "::endgroup::"
        if [ "$RC" != "0" ] || ! grep -q "\[  PASSED  \]" "$LOG_DIR/$NAME.txt"; then
            echo "::error::$NAME failed (exit $RC)"
            grep -E "^\[  FAILED  \]" "$LOG_DIR/$NAME.txt" | sort -u | head -n 20 || true
            FAILED=1
        else
            echo "$NAME: $(grep -E "^\[  PASSED  \]" "$LOG_DIR/$NAME.txt" | head -n 1) in ${SECONDS_TAKEN} s"
        fi
    done
    echo "spawned bundles: $(($(date +%s) - TOTAL_START)) s"
    for app in ${LAUNCHED[@]+"${LAUNCHED[@]}"}; do launch_bundle "$app"; done
    echo "all bundles: $(($(date +%s) - TOTAL_START)) s"
else
    for app in "${APPS[@]}"; do launch_bundle "$app"; done
fi

if [ "$FAILED" -ne 0 ]; then
    echo ""
    echo "Some tests failed!"
    exit 1
fi
