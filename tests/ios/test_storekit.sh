#!/bin/sh
# StoreKit bridge tests (ios/app/Tina4Store.swift) against Apple's local StoreKit
# test store, on an iOS Simulator or on this Mac. macOS with Xcode 15+ and xcodegen.
#   sh tests/ios/test_storekit.sh                            # iOS Simulator
#   TINA4_SIM=<udid or name> sh tests/ios/test_storekit.sh   # pick the Simulator
#   sh tests/ios/test_storekit.sh macos                      # this Mac (macOS 14+)
set -eu
HERE="$(cd "$(dirname "$0")/storekit" && pwd)"
command -v xcodegen >/dev/null 2>&1 || { echo "FAIL: xcodegen not installed (brew install xcodegen)"; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }

DD="$(mktemp -d)"; trap 'rm -rf "${DD:?}"' EXIT
scheme=StoreBridgeTests; sim="${TINA4_SIM:-}"
if [ "${1:-}" = "macos" ]; then
  scheme=StoreBridgeTestsMac; dest="platform=macOS,arch=$(uname -m)"
else
if [ -z "$sim" ]; then
  sim="$(xcrun simctl list devices available | sed -n 's/^ *iPhone[^(]*(\([0-9A-F-]\{36\}\)).*/\1/p' | head -1)"
fi
[ -n "$sim" ] || { echo "FAIL: no iPhone Simulator available"; exit 1; }
case "$sim" in *-*-*-*-*) dest="id=$sim" ;; *) dest="platform=iOS Simulator,name=$sim" ;; esac
fi

echo "== xcodegen"
( cd "$HERE" && xcodegen --quiet )
echo "== xcodebuild test ($dest)"
xcodebuild test -project "$HERE/Tina4StoreKitTests.xcodeproj" -scheme "$scheme" \
  -destination "$dest" -derivedDataPath "$DD" \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 60 2>&1 \
  | grep -E "Test Case|Executed|error:|\*\* TEST" || true
# xcodebuild's own status decides pass/fail, read from the result bundle summary
xcrun xcresulttool get test-results summary --path "$(ls -d "$DD"/Logs/Test/*.xcresult | head -1)" \
  > "$DD/summary.json"
python3 - "$DD/summary.json" "$scheme" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
p, f, k = s.get("passedTests", 0), s.get("failedTests", 0), s.get("skippedTests", 0)
print(f"storekit ({sys.argv[2]}): {p} passed, {f} failed, {k} skipped")
sys.exit(0 if f == 0 and k == 0 and p > 0 else 1)
PY
[ $? -eq 0 ] || exit 1
# the iOS test host carries the brand icon (it shows on the simulator's home screen)
if [ "$scheme" = StoreBridgeTests ]; then
  host="$(find "$DD/Build/Products" -name StoreHost.app -maxdepth 2 | head -1)"
  if /usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName" "$host/Info.plist" 2>/dev/null | grep -q AppIcon; then
    echo "storekit: StoreHost has its app icon"
  else
    echo "FAIL: StoreHost has no app icon"; exit 1
  fi
fi
