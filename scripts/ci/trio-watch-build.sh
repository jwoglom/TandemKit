#!/usr/bin/env bash
# Trio's Watch app, with the TandemKit-watchOS it links, built unsigned for a watch.
# TRIO_WATCH_ARCHS names the architectures, space-separated (arm64 arm64_32).
#
# Environment: TRIO_DIR, TRIO_DERIVED_DATA, LOG_DIR, TRIO_WATCH_ARCHS.
set -euo pipefail

: "${TRIO_DIR:?}" "${TRIO_DERIVED_DATA:?}" "${LOG_DIR:?}" "${TRIO_WATCH_ARCHS:?}"

for arch in ${TRIO_WATCH_ARCHS}; do
  if [[ ! "$arch" =~ ^[a-z0-9_]+$ ]]; then
    echo "not an architecture: $arch" >&2
    exit 2
  fi
done

mkdir -p "$LOG_DIR"
# Its own derived data: the simulator build next to it is keyed and cached on the phone app's.
xcodebuild build -workspace "$TRIO_DIR/Trio.xcworkspace" -scheme "Trio Watch App" -configuration Debug \
  -destination "generic/platform=watchOS" -derivedDataPath "${TRIO_DERIVED_DATA}-watch" \
  -skipMacroValidation -skipPackagePluginValidation -quiet \
  ARCHS="${TRIO_WATCH_ARCHS}" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  2>&1 | tee "$LOG_DIR/xcodebuild-trio-watch.log"
