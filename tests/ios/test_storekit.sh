#!/bin/sh
# StoreKit bridge tests (ios/app/Tina4Store.swift) on an iOS Simulator, against
# Apple's local StoreKit test store. macOS with Xcode 15+ and xcodegen only.
#   sh tests/ios/test_storekit.sh
#   TINA4_SIM=<udid or name> sh tests/ios/test_storekit.sh   # pick the Simulator
set -eu
HERE="$(cd "$(dirname "$0")/storekit" && pwd)"
command -v xcodegen >/dev/null 2>&1 || { echo "FAIL: xcodegen not installed (brew install xcodegen)"; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }

DD="$(mktemp -d)"; trap 'rm -rf "${DD:?}"' EXIT
sim="${TINA4_SIM:-}"
if [ -z "$sim" ]; then
  sim="$(xcrun simctl list devices available | sed -n 's/^ *iPhone[^(]*(\([0-9A-F-]\{36\}\)).*/\1/p' | head -1)"
fi
[ -n "$sim" ] || { echo "FAIL: no iPhone Simulator available"; exit 1; }
case "$sim" in *-*-*-*-*) dest="id=$sim" ;; *) dest="platform=iOS Simulator,name=$sim" ;; esac

echo "== xcodegen"
( cd "$HERE" && xcodegen --quiet )
echo "== xcodebuild test ($dest)"
xcodebuild test -project "$HERE/Tina4StoreKitTests.xcodeproj" -scheme StoreBridgeTests \
  -destination "$dest" -derivedDataPath "$DD" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 60 2>&1 \
  | grep -E "Test Case|Executed|error:|\*\* TEST" || true
# xcodebuild's own status decides pass/fail, read from the result bundle summary
xcrun xcresulttool get test-results summary --path "$(ls -d "$DD"/Logs/Test/*.xcresult | head -1)" \
  > "$DD/summary.json"
python3 - "$DD/summary.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
p, f, k = s.get("passedTests", 0), s.get("failedTests", 0), s.get("skippedTests", 0)
print(f"storekit: {p} passed, {f} failed, {k} skipped")
sys.exit(0 if f == 0 and k == 0 and p > 0 else 1)
PY
