#!/usr/bin/env bash
# Trio's own unit tests, built against this TandemKit in the derived data scripts/trio-test.sh built Trio in.
# TRIO_UNIT_TESTS names them, space-separated, as xcodebuild's -only-testing does (TrioTests/SomeSuite).
#
# Environment: TRIO_DIR, TRIO_DERIVED_DATA, SIMULATOR_UDID, LOG_DIR, TRIO_UNIT_TESTS; TRIO_TEAM as trio-test.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
: "${TRIO_DIR:?}" "${TRIO_DERIVED_DATA:?}" "${SIMULATOR_UDID:?}" "${LOG_DIR:?}" "${TRIO_UNIT_TESTS:?}"

only=()
for name in ${TRIO_UNIT_TESTS}; do
  if [[ ! "$name" =~ ^[A-Za-z0-9_./-]+$ ]]; then
    echo "not a test identifier: $name" >&2
    exit 2
  fi
  only+=("-only-testing:$name")
done

mkdir -p "$LOG_DIR"
# The settings Trio was built with, so the app is not built again.
xcodebuild test -workspace "$TRIO_DIR/Trio.xcworkspace" -scheme "Trio Tests" -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" -derivedDataPath "$TRIO_DERIVED_DATA" \
  -xcconfig "$ROOT/VirtualPump.xcconfig" -skipMacroValidation -skipPackagePluginValidation \
  DEVELOPER_TEAM="${TRIO_TEAM:-TANDEMKITCI}" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- PROVISIONING_PROFILE_SPECIFIER= \
  CI=true "${only[@]}" 2>&1 | tee "$LOG_DIR/xcodebuild-trio-unit-tests.log"
