#!/usr/bin/env bash
# Trio's Watch app tests (the "Trio Watch AppTests" scheme) on a watch simulator. Nothing else compiles them:
# Trio's own workflow only builds the Watch app.
#
# Environment: TRIO_DIR, TRIO_DERIVED_DATA, LOG_DIR; TRIO_TEAM as trio-test.sh.
set -euo pipefail

: "${TRIO_DIR:?}" "${TRIO_DERIVED_DATA:?}" "${LOG_DIR:?}"

udid="$(python3 - <<'PY'
import json, re, subprocess, sys

def simctl(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True)

def version(runtime):
    return tuple(int(n) for n in re.findall(r"\d+", runtime.rsplit("watchOS", 1)[-1]))

devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
runtimes = sorted((rt for rt in devices if ".watchOS-" in rt), key=version, reverse=True)
for rt in runtimes:
    for device in devices[rt]:
        if device.get("isAvailable"):
            print(device["udid"])
            sys.exit(0)

# A runner with a watchOS runtime and no watch on it yet.
listing = json.loads(simctl("list", "runtimes", "devicetypes", "-j"))
installed = sorted(
    (rt["identifier"] for rt in listing["runtimes"] if rt.get("isAvailable") and ".watchOS-" in rt["identifier"]),
    key=version, reverse=True)
watches = [dt["identifier"] for dt in listing["devicetypes"] if dt.get("productFamily") == "Apple Watch"]
if not installed or not watches:
    sys.exit("this runner has no watchOS simulator runtime")
print(simctl("create", "TandemKit CI Watch", watches[-1], installed[0]).strip())
PY
)"
echo "Watch simulator: $udid"

mkdir -p "$LOG_DIR"
log="$LOG_DIR/xcodebuild-trio-watch-tests.log"
# trio-watch-build.sh's derived data: the watch's kits are built there, for the device SDK beside this one.
xcodebuild test -workspace "$TRIO_DIR/Trio.xcworkspace" -scheme "Trio Watch AppTests" -configuration Debug \
  -destination "platform=watchOS Simulator,id=$udid" -derivedDataPath "${TRIO_DERIVED_DATA}-watch" \
  -skipMacroValidation -skipPackagePluginValidation \
  DEVELOPER_TEAM="${TRIO_TEAM:-TANDEMKITCI}" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- PROVISIONING_PROFILE_SPECIFIER= \
  CI=true 2>&1 | tee "$log"

# On a watch simulator xcodebuild prints a line per Swift Testing test and no count, and a bundle with no tests passes.
passed="$(grep -c -E "^Test case '.*' passed on " "$log" || true)"
echo "Watch app tests passed: $passed"
if [ "$passed" -eq 0 ]; then
  echo "no Watch app test ran" >&2
  exit 1
fi
