#!/usr/bin/env bash
# `apt-get update` that a third-party source of the runner image cannot fail.
#
# The GitHub Ubuntu images list sources these actions install nothing from
# (packages.microsoft.com, PPAs). When one of them answers 403 or its signature lapses,
# apt-get update exits 100, and the job died with it although every index it needed had
# been fetched. This retries the update twice, then goes on with a warning when every
# error names another source; an error of apt.llvm.org or of the Ubuntu archive
# (*.ubuntu.com) still fails. Used by setup-cpp-build-tools and cmake-build-wasm.
set -uo pipefail

LOG="${RUNNER_TEMP:-/tmp}/apt-update.log"
for attempt in 1 2 3; do
    if sudo apt-get update 2>&1 | tee "$LOG"; then
        exit 0
    fi
    if [ "$attempt" -lt 3 ]; then
        echo "apt-get update failed (attempt $attempt of 3), retrying"
        sleep $((attempt * 5))
    fi
done

ERRORS=$(grep -E '^(E|Err):' "$LOG" || true)
if [ -z "$ERRORS" ] || printf '%s\n' "$ERRORS" | grep -qE 'apt\.llvm\.org|ubuntu\.com'; then
    echo "::error::apt-get update failed for a source the job installs from:"
    printf '%s\n' "$ERRORS"
    exit 1
fi
echo "::warning::apt-get update failed only for sources these actions install nothing from, going on without them: $(printf '%s' "$ERRORS" | tr '\n' ' ')"
exit 0
