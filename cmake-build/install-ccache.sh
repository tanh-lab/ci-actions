#!/usr/bin/env bash
# Install a pinned ccache release into $RUNNER_TEMP/ccache-bin, put it first in PATH and
# write the cache settings into the job environment. Exit status 0: ccache is usable.
#
# Reads CCACHE_VERSION_INPUT, CCACHE_MAXSIZE_INPUT, RUNNER_OS, RUNNER_ARCH, RUNNER_TEMP,
# GITHUB_WORKSPACE, GITHUB_PATH, GITHUB_ENV.
set -euo pipefail

VERSION="${CCACHE_VERSION_INPUT:-4.14.3}"

# sha256 of the release archives of the default version (the digests GitHub lists for the
# release assets of github.com/ccache/ccache v4.14.3).
checksum_for() {
    case "$1" in
        ccache-4.14.3-darwin.tar.gz) echo 764dd2a8100ff83e6bbd7b9a1e2016cc401be34bee8a70ea99698186622c34d5 ;;
        ccache-4.14.3-linux-x86_64-glibc.tar.gz) echo 9ac91421d7372565118cb421e4dc2d03f273a11ab81ab9e051fd1cb4577222d7 ;;
        ccache-4.14.3-linux-aarch64-glibc.tar.gz) echo 5af4c73f9a2c2ed27c17e48cf06868202738fecf8036cfbcdd7eb679930670cb ;;
        ccache-4.14.3-windows-x86_64.zip) echo c845c3d65be81954c75659145a522a793a27586bf940c5dcfe18af33fa1a67dd ;;
        ccache-4.14.3-windows-aarch64.zip) echo 4c12ee652936c83b7730ff16f93c86e9e905a91aed9549ce1304185f33c8b3e4 ;;
        *) echo "" ;;
    esac
}

case "${RUNNER_OS}-${RUNNER_ARCH}" in
    Linux-X64) ASSET="ccache-${VERSION}-linux-x86_64-glibc.tar.gz" ;;
    Linux-ARM64) ASSET="ccache-${VERSION}-linux-aarch64-glibc.tar.gz" ;;
    macOS-*) ASSET="ccache-${VERSION}-darwin.tar.gz" ;;  # universal
    Windows-X64) ASSET="ccache-${VERSION}-windows-x86_64.zip" ;;
    Windows-ARM64) ASSET="ccache-${VERSION}-windows-aarch64.zip" ;;
    *)
        echo "no ccache release for ${RUNNER_OS}-${RUNNER_ARCH}"
        exit 1
        ;;
esac

BIN_DIR="${RUNNER_TEMP}/ccache-bin"
WORK="${RUNNER_TEMP}/ccache-download"
rm -rf "$BIN_DIR" "$WORK"
mkdir -p "$BIN_DIR" "$WORK"

URL="https://github.com/ccache/ccache/releases/download/v${VERSION}/${ASSET}"
echo "downloading $URL"
curl -fsSL --retry 3 --retry-delay 2 --max-time 120 -o "$WORK/$ASSET" "$URL"

EXPECTED=$(checksum_for "$ASSET")
if [ -n "$EXPECTED" ]; then
    # From stdin: given a path with backslashes (Windows), sha256sum escapes it and puts
    # a backslash in front of the hash.
    if command -v sha256sum > /dev/null; then
        ACTUAL=$(sha256sum < "$WORK/$ASSET" | cut -d ' ' -f 1)
    else
        ACTUAL=$(shasum -a 256 < "$WORK/$ASSET" | cut -d ' ' -f 1)
    fi
    if [ "$ACTUAL" != "$EXPECTED" ]; then
        echo "checksum mismatch for $ASSET: expected $EXPECTED, got $ACTUAL"
        exit 1
    fi
else
    echo "::notice::no checksum known for $ASSET - installed unverified"
fi

case "$ASSET" in
    *.zip)
        unzip -q "$WORK/$ASSET" -d "$WORK"
        cp "$(find "$WORK" -name ccache.exe -type f | head -n 1)" "$BIN_DIR/ccache.exe"
        ;;
    *)
        tar -xzf "$WORK/$ASSET" -C "$WORK"
        cp "$(find "$WORK" -name ccache -type f | head -n 1)" "$BIN_DIR/ccache"
        chmod +x "$BIN_DIR/ccache"
        ;;
esac
rm -rf "$WORK"

"$BIN_DIR/ccache" --version | head -n 1

# First in PATH for the following steps: runner images ship their own, older ccache
# (Chocolatey on Windows), which must not shadow this one.
if command -v cygpath > /dev/null; then
    cygpath -w "$BIN_DIR" >> "$GITHUB_PATH"
    CACHE_DIR=$(cygpath -m "${RUNNER_TEMP}/ccache")
    BASE_DIR=$(cygpath -m "${GITHUB_WORKSPACE}")
else
    echo "$BIN_DIR" >> "$GITHUB_PATH"
    CACHE_DIR="${RUNNER_TEMP}/ccache"
    BASE_DIR="${GITHUB_WORKSPACE}"
fi
mkdir -p "${RUNNER_TEMP}/ccache"

{
    echo "CCACHE_DIR=${CACHE_DIR}"
    echo "CCACHE_MAXSIZE=${CCACHE_MAXSIZE_INPUT:-500M}"
    # Paths under the checkout are hashed relative to it, and the working directory is
    # left out of the hash, so a checkout at another path still hits.
    echo "CCACHE_BASEDIR=${BASE_DIR}"
    echo "CCACHE_NOHASHDIR=true"
} >> "$GITHUB_ENV"
