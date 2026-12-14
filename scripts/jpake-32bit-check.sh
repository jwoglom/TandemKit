#!/usr/bin/env bash
# Runs JpakeMathCheck where Int is 32 bits, as it is on a watch built for arm64_32: NativeP256's known
# answers and JPAKE on it, built for wasm32 and run under wasmtime. The Linux unit tests run the same
# checks (NativeP256KnownAnswers) where Int is 64 bits.
#
# Downloads the Swift SDK for WASI and wasmtime into JPAKE_CHECK_CACHE (default .cache/jpake-32bit-check),
# each checked against the SHA-256 below, and builds there. Needs a Swift 6.1 compiler, which is what
# that SDK's modules load in, plus curl, unzip, tar and xz. WASMTIME names a wasmtime to use instead of
# the download, which is for x86_64 Linux only.
#
# Usage: scripts/jpake-32bit-check.sh
set -euo pipefail

SWIFT_SERIES="6.1"
SDK_ID="6.1-RELEASE-wasm32-unknown-wasi"
SDK_URL="https://github.com/swiftwasm/swift/releases/download/swift-wasm-6.1-RELEASE/swift-wasm-6.1-RELEASE-wasm32-unknown-wasi.artifactbundle.zip"
SDK_SHA256="7550b4c77a55f4b637c376f5d192f297fe185607003a6212ad608276928db992"
WASMTIME_VERSION="v36.0.2"
WASMTIME_URL="https://github.com/bytecodealliance/wasmtime/releases/download/${WASMTIME_VERSION}/wasmtime-${WASMTIME_VERSION}-x86_64-linux.tar.xz"
WASMTIME_SHA256="b982d71407b70633707bab9b7bdcaa4a37b98cd2ed55094f864a9ec7bcf0c40d"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="${JPAKE_CHECK_CACHE:-$REPO_DIR/.cache/jpake-32bit-check}"
mkdir -p "$CACHE"
CACHE="$(cd "$CACHE" && pwd)"

fail() {
  echo "jpake-32bit-check: $*" >&2
  exit 1
}

swift_version="$(swift --version 2>&1 | head -n1)"
[[ "$swift_version" == *"Swift version ${SWIFT_SERIES}"[.\ ]* ]] \
  || fail "needs Swift ${SWIFT_SERIES}.x for the ${SDK_ID} SDK, found: ${swift_version}"

download() {
  local url="$1" sha256="$2" out="$3"
  curl -fsSL --retry 3 -o "$out" "$url"
  echo "${sha256}  ${out}" | sha256sum -c --quiet - || fail "checksum mismatch for ${url}"
}

if ! swift sdk list --swift-sdks-path "$CACHE/swift-sdks" 2>/dev/null | grep -qx "$SDK_ID"; then
  echo "Installing the Swift SDK for WASI into $CACHE/swift-sdks"
  mkdir -p "$CACHE/swift-sdks"
  download "$SDK_URL" "$SDK_SHA256" "$CACHE/wasi-sdk.artifactbundle.zip"
  swift sdk install --swift-sdks-path "$CACHE/swift-sdks" "$CACHE/wasi-sdk.artifactbundle.zip"
  rm -f "$CACHE/wasi-sdk.artifactbundle.zip"
fi

if [[ -z "${WASMTIME:-}" ]]; then
  WASMTIME="$CACHE/wasmtime-${WASMTIME_VERSION}/wasmtime"
  if [[ ! -x "$WASMTIME" ]]; then
    [[ "$(uname -sm)" == "Linux x86_64" ]] || fail "no pinned wasmtime for $(uname -sm); set WASMTIME to one"
    echo "Installing wasmtime ${WASMTIME_VERSION} into $(dirname "$WASMTIME")"
    mkdir -p "$(dirname "$WASMTIME")"
    download "$WASMTIME_URL" "$WASMTIME_SHA256" "$CACHE/wasmtime.tar.xz"
    tar -xJf "$CACHE/wasmtime.tar.xz" -C "$(dirname "$WASMTIME")" --strip-components 1
    rm -f "$CACHE/wasmtime.tar.xz"
  fi
fi

# Release: an unoptimized wasm32 build takes minutes over what this takes seconds for, and overflow still traps.
swift build -c release --package-path "$REPO_DIR/JpakeMathCheck" --build-path "$CACHE/build" \
  --swift-sdks-path "$CACHE/swift-sdks" --swift-sdk "$SDK_ID"

"$WASMTIME" run "$CACHE/build/release/JpakeMathCheck.wasm" | tee "$CACHE/run.log"

grep -qx "Int is 4 bytes" "$CACHE/run.log" || fail "the checks did not run where Int is 32 bits"
grep -q '^ok ' "$CACHE/run.log" || fail "no check ran"
echo "jpake-32bit-check: every check passed where Int is 32 bits"
