#!/bin/sh
# `tina4pascal build ios`: keys in the built app's Info.plist follow tina4.json.
#   - export compliance: "usesNonExemptEncryption" (true / false / not set)
#   - background modes: "ios": {"backgroundModes": [...]} (none unless listed)
# Real unsigned device builds of a fixture project (no doubles).
# macOS with Xcode, xcodegen and the iOS FPC cross (tina4pascal setup ios).
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }
T="$(mktemp -d)"
trap 'rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }

P="$T/encdemo"; mkdir -p "$P"
printf '<body><p>ENC-DEMO</p></body>\n' > "$P/app.html"
cat > "$P/main.pas" <<'PAS'
program encdemo;
{$mode delphi}{$H+}
uses SysUtils, Tina4App;
begin
  RunApp('Enc Demo', GetCurrentDir, 'app.html', '{}', '', 320, 240);
end.
PAS
fixture() { # fixture <json line or empty> [<ios object or empty>]
  { printf '{\n  "name": "encdemo",\n  "title": "Enc Demo",\n'
    [ -n "$1" ] && printf '  %s,\n' "$1"
    [ -n "${2:-}" ] && printf '  "ios": %s,\n' "$2"
    printf '  "bundleId": "com.tina4.tests.encdemo",\n  "main": "main.pas",\n'
    printf '  "versionName": "1.2.3",\n  "versionCode": 9\n}\n'
  } > "$P/tina4.json"
}
build() { out="$(cd "$P" && sh "$CLI" build ios 2>&1)"; rc=$?
  [ $rc -eq 0 ] || printf '%s\n' "$out" | tail -15
  INFO="$(find "$P/build/ios/dd/Build/Products" -maxdepth 3 -name Info.plist -path '*iphoneos/*.app/Info.plist' 2>/dev/null | head -1)"; }
key() { /usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$INFO" 2>/dev/null; }
# the declared background modes, one line, e.g. "audio location"; "" when none
modes() { plutil -extract UIBackgroundModes json -o - "$INFO" 2>/dev/null | tr -d '[]"' | tr ',' ' '; }
nomodes() { [ -f "$INFO" ] && ! plutil -extract UIBackgroundModes json -o - "$INFO" >/dev/null 2>&1; }

echo "→ build ios: usesNonExemptEncryption false"
fixture '"usesNonExemptEncryption": false'; build
check "false: build ios succeeds"            '[ $rc -eq 0 ] && [ -f "$INFO" ]'
check "false: the app declares false"        '[ "$(key)" = "false" ]'
check "false: build number from versionCode" '[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$INFO" 2>/dev/null)" = "9" ]'
check "no backgroundModes: no UIBackgroundModes key" 'nomodes'

echo "→ build ios: usesNonExemptEncryption true, backgroundModes [location]"
fixture '"usesNonExemptEncryption": true' '{"backgroundModes": ["location"]}'; build
check "true: build ios succeeds"             '[ $rc -eq 0 ] && [ -f "$INFO" ]'
check "true: the app declares true"          '[ "$(key)" = "true" ]'
check "[location]: exactly location declared"  '[ "$(modes)" = "location" ]'

echo "→ build ios: no answer, backgroundModes [audio, location]"
fixture '' '{"backgroundModes": ["audio", "location"]}'; build
check "unset: build ios succeeds"            '[ $rc -eq 0 ] && [ -f "$INFO" ]'
check "unset: no encryption key"             '[ -f "$INFO" ] && ! /usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$INFO" >/dev/null 2>&1'
check "[audio, location]: both declared"      '[ "$(modes)" = "audio location" ]'

echo "→ build ios: a non-boolean answer"
fixture '"usesNonExemptEncryption": "no"'
out="$(cd "$P" && sh "$CLI" build ios 2>&1)"; rc=$?
check "bad value: build ios refuses"         '[ $rc -ne 0 ] && printf "%s" "$out" | grep -q "usesNonExemptEncryption must be true or false"'

echo "→ build ios: an unknown background mode"
fixture '' '{"backgroundModes": ["gps"]}'
out="$(cd "$P" && sh "$CLI" build ios 2>&1)"; rc=$?
check "unknown mode: build ios refuses"      '[ $rc -ne 0 ] && printf "%s" "$out" | grep -q "ios.backgroundModes: unknown mode gps"'

echo "ios build: $pass passed, $fail failed"
[ $fail -eq 0 ]
