#!/usr/bin/env bash
# Install the emulator and a system image, create an AVD and start it. Runs detached;
# its output is the log cmake-test-android prints. Reads EMU_API_LEVEL, EMU_ARCH,
# EMU_TARGET and the runner's ANDROID_HOME.
set -euo pipefail

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?no Android SDK on this runner}}"
TOOLS="$SDK/cmdline-tools/latest/bin"
IMAGE="system-images;android-${EMU_API_LEVEL};${EMU_TARGET};${EMU_ARCH}"
AVD="tanh-test"
# One place for the AVD, said to both tools: avdmanager and the emulator otherwise look in
# different directories (~/.config/.android/avd and ~/.android/avd).
export ANDROID_AVD_HOME="$HOME/.android/avd"
mkdir -p "$ANDROID_AVD_HOME"

echo "$(date +%T) installing emulator, platform-tools and $IMAGE"
# `yes` gets a SIGPIPE when sdkmanager is done; that is not a failure.
set +o pipefail
yes | "$TOOLS/sdkmanager" --install emulator platform-tools "$IMAGE" > /dev/null
set -o pipefail

echo "$(date +%T) creating the AVD"
echo no | "$TOOLS/avdmanager" create avd --force -n "$AVD" -k "$IMAGE" > /dev/null

echo "$(date +%T) starting the emulator"
exec "$SDK/emulator/emulator" -avd "$AVD" \
    -no-window -no-snapshot -no-audio -no-boot-anim -gpu swiftshader_indirect -accel on
