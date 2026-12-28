#!/bin/sh
# `tina4pascal release macos`: the Mac App Store bundle, built from a real
# store-enabled fixture project (no doubles). macOS with Xcode only.
#   sh tests/cli/test_macos_release.sh                       # bundle checks, ad-hoc signed
#   TINA4_TEST_EXPORT=1 sh tests/cli/test_macos_release.sh   # + Xcode export to a signed .pkg
#                                                            #   (needs an Apple team: TINA4_IOS_TEAM)
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
command -v xcrun >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }
T="$(mktemp -d)"; BID="com.tina4.tests.storedemo"
CONTAINER="$HOME/Library/Containers/$BID"     # macOS owns it; only our dump file is removed
dump="$CONTAINER/Data/tmp/tina4-test-dump.html"
trap 'rm -rf "${T:?}"; rm -f "$dump"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }

# ---- fixture: a scaffold-style app that sells one product ----------------
P="$T/storedemo"; mkdir -p "$P/assets" "$P/branding"
cat > "$P/tina4.json" <<'JSON'
{
  "name": "storedemo",
  "title": "Store Demo",
  "bundleId": "com.tina4.tests.storedemo",
  "main": "main.pas",
  "versionName": "2.3.4",
  "versionCode": 7,
  "usesNonExemptEncryption": false,
  "macIcon": "branding/icon.icns",
  "macos": {
    "category": "public.app-category.puzzle-games",
    "resources": ["branding/extra.txt"]
  },
  "store": {
    "products": [
      { "id": "demo_unlock", "type": "non-consumable", "title": "Unlock", "price": "0.99" }
    ]
  }
}
JSON
cat > "$P/main.pas" <<'PAS'
program storedemo;
{$mode delphi}{$H+}
uses SysUtils, Tina4App;
begin
  // the scaffold's style: the page is "in the working directory"
  RunApp('Store Demo', GetCurrentDir, 'app.html', '{}', '', 320, 240);
end.
PAS
printf '<body><p id="m">STORE-DEMO-MARKER</p><img src="assets/dot.svg"></body>\n' > "$P/app.html"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>\n' > "$P/assets/dot.svg"
printf 'extra resource\n' > "$P/branding/extra.txt"
# a real .icns: a 1x1 PNG scaled up, converted by sips
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' \
  | base64 -D > "$T/px.png"
sips -z 512 512 "$T/px.png" --out "$T/icon.png" >/dev/null 2>&1
sips -s format icns "$T/icon.png" --out "$P/branding/icon.icns" >/dev/null 2>&1

# ---- 1. release macos (ad-hoc signed bundle, no Apple account) ------------
out="$(cd "$P" && TINA4_MACOS_SIGN=adhoc sh "$CLI" release macos 2>&1)"; rc=$?
[ $rc -eq 0 ] || printf '%s\n' "$out" | tail -15
APP="$P/build/macos-store/Store Demo.app"; BIN="$APP/Contents/MacOS/storedemo"
INFO="$APP/Contents/Info.plist"; RES="$APP/Contents/Resources"
check "release macos succeeds"              '[ $rc -eq 0 ]'
check "the bundle is named after the title" '[ -d "$APP" ]'
check "the executable is in Contents/MacOS" '[ -x "$BIN" ]'
check "bundle id from tina4.json"           '[ "$(plist "$INFO" CFBundleIdentifier)" = "$BID" ]'
check "version from versionName"            '[ "$(plist "$INFO" CFBundleShortVersionString)" = "2.3.4" ]'
check "build number from versionCode"       '[ "$(plist "$INFO" CFBundleVersion)" = "7" ]'
check "executable name"                     '[ "$(plist "$INFO" CFBundleExecutable)" = "storedemo" ]'
check "display name from title"             '[ "$(plist "$INFO" CFBundleDisplayName)" = "Store Demo" ]'
check "category from macos.category"        '[ "$(plist "$INFO" LSApplicationCategoryType)" = "public.app-category.puzzle-games" ]'
check "minimum macOS 12 (StoreKit 2)"       '[ "$(plist "$INFO" LSMinimumSystemVersion)" = "12.0" ]'
check "app icon from macIcon"               '[ "$(plist "$INFO" CFBundleIconFile)" = "AppIcon" ] && [ -f "$RES/AppIcon.icns" ]'
check "encryption answer false is declared"  '[ "$(plist "$INFO" ITSAppUsesNonExemptEncryption)" = "false" ]'
check "the page is bundled"                 '[ -f "$RES/app.html" ]'
check "assets/ is bundled"                  '[ -f "$RES/assets/dot.svg" ]'
check "macos.resources entries are bundled" '[ -f "$RES/branding/extra.txt" ]'
check "nothing but code in Contents/MacOS"  '[ "$(ls "$APP/Contents/MacOS")" = "storedemo" ]'
check "links StoreKit (store build)"        'otool -L "$BIN" | grep -q StoreKit.framework'
check "carries the Swift StoreKit bridge"   'strings "$BIN" | grep -q "product not loaded from the App Store"'
ents="$(codesign -d --entitlements :- "$APP" 2>/dev/null)"
check "App Sandbox entitlement"             'printf "%s" "$ents" | grep -q "com.apple.security.app-sandbox"'
check "the bundle's signature verifies"     'codesign --verify --deep --strict "$APP" 2>/dev/null'

# ---- 1b. the encryption key follows the developer's answer, never a guess -----
sed -i '' 's/"usesNonExemptEncryption": false/"usesNonExemptEncryption": true/' "$P/tina4.json"
out="$(cd "$P" && TINA4_MACOS_SIGN=adhoc sh "$CLI" release macos 2>&1)"; rc=$?
[ $rc -eq 0 ] || printf '%s\n' "$out" | tail -15
check "encryption answer true is declared"   '[ $rc -eq 0 ] && [ "$(plist "$INFO" ITSAppUsesNonExemptEncryption)" = "true" ]'
sed -i '' 's/"usesNonExemptEncryption": true/"usesNonExemptEncryption": "yes"/' "$P/tina4.json"
out="$(cd "$P" && TINA4_MACOS_SIGN=adhoc sh "$CLI" release macos 2>&1)"; rc=$?
check "a non-boolean answer is refused"      '[ $rc -ne 0 ] && printf "%s" "$out" | grep -q "usesNonExemptEncryption must be true or false"'
sed -i '' '/"usesNonExemptEncryption"/d' "$P/tina4.json"
out="$(cd "$P" && TINA4_MACOS_SIGN=adhoc sh "$CLI" release macos 2>&1)"; rc=$?
[ $rc -eq 0 ] || printf '%s\n' "$out" | tail -15
check "no answer: no encryption key (App Store Connect asks)" '[ $rc -eq 0 ] && [ -f "$INFO" ] && ! /usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$INFO" >/dev/null 2>&1'

# ---- 2. Finder launch: cwd "/", the page comes from Contents/Resources -------
rm -f "$dump"
( cd / && "$BIN" --dump-html "$dump" >/dev/null 2>&1 )
check "from cwd / the bundled page renders" '[ -f "$dump" ] && grep -q "STORE-DEMO-MARKER" "$dump"'

# ---- 3. negative: no store products, no StoreKit -----------------------------
sed -i '' '/"store"/,/^  }$/d' "$P/tina4.json"
sed -i '' 's/"resources": \["branding\/extra.txt"\]$/"resources": ["branding\/extra.txt"]/' "$P/tina4.json"
printf '%s' "$(sed '$!N;s/,\n}$/\n}/;P;D' "$P/tina4.json")" > "$P/tina4.json.new" && mv "$P/tina4.json.new" "$P/tina4.json"
out="$(cd "$P" && TINA4_MACOS_SIGN=adhoc sh "$CLI" release macos 2>&1)"; rc=$?
[ $rc -eq 0 ] || printf '%s\n' "$out" | tail -15
check "release macos without products succeeds" '[ $rc -eq 0 ]'
check "no products: StoreKit is not linked"     '[ -x "$BIN" ] && ! otool -L "$BIN" | grep -q StoreKit.framework'
( cd "$P" && sh "$CLI" build macos >/dev/null 2>&1 )
check "build macos (dev) does not link StoreKit" '[ -x "$P/build/macos/storedemo" ] && ! otool -L "$P/build/macos/storedemo" | grep -q StoreKit.framework'

# ---- 4. a failing Xcode export says why (real xcodebuild, a team with no account)
# Xcode's failure must reach the user with the CLI's hint, not end the script
# silently with xcodebuild's exit code (seen: "publish macos" exit 70, no text).
out="$(cd "$P" && TINA4_IOS_TEAM=ZZZZZZZZZZ sh "$CLI" release macos 2>&1)"; rc=$?
check "failed export: release macos fails"        '[ $rc -ne 0 ]'
check "failed export: release macos says why"     'printf "%s" "$out" | grep -q "export failed"'
mkdir -p "$P/build/macos-store/storedemo.xcarchive"
out="$(cd "$P" && TINA4_IOS_TEAM=ZZZZZZZZZZ sh "$CLI" publish macos 2>&1)"; rc=$?
check "failed upload: publish macos fails"        '[ $rc -ne 0 ]'
# an empty archive never reaches the upload: the release check (ADR-0022) stops it
check "broken build: publish macos refuses, nothing uploaded" 'printf "%s" "$out" | grep -q "release check failed: nothing uploaded"'
# publish ios had the same flaw
mkdir -p "$P/build/ios/storedemo.xcarchive"
out="$(cd "$P" && TINA4_IOS_TEAM=ZZZZZZZZZZ sh "$CLI" publish ios 2>&1)"; rc=$?
check "failed upload: publish ios fails"          '[ $rc -ne 0 ]'
# an empty archive never reaches the upload: the release check (ADR-0022) stops it
check "broken build: publish ios refuses, nothing uploaded" 'printf "%s" "$out" | grep -q "release check failed: nothing uploaded"'

# ---- 5. optional: Xcode export to a signed .pkg (needs the Apple team) -------
if [ "${TINA4_TEST_EXPORT:-0}" = "1" ]; then
  out="$(cd "$P" && sh "$CLI" release macos 2>&1)"; rc=$?
  [ $rc -eq 0 ] || printf '%s\n' "$out" | tail -15
  PKG="$P/build/macos-store/storedemo.pkg"
  check "export: release macos succeeds"     '[ $rc -eq 0 ]'
  check "export: a .pkg is produced"         '[ -f "$PKG" ]'
  check "export: the .pkg is signed"         'pkgutil --check-signature "$PKG" | grep -q "Installer"'
fi

echo "macos release: $pass passed, $fail failed"
[ $fail -eq 0 ]
