#!/bin/sh
# `tina4pascal release check <ios|macos|android>` audits the BUILT artifact
# (ADR-0022): a real signed IPA, a real signed Mac .pkg, a real signed AAB.
# Each defect is made for real (tina4.json changed after the build, a plist
# edited inside a copy, a signature stripped or replaced) and must give its
# own ✗ line and a non-zero exit. No doubles.
#   TINA4_IOS_TEAM=<team id> sh tests/cli/test_release_check.sh
# Needs: Xcode signed in with that team, xcodegen + the iOS cross
# (tina4pascal setup ios), and the Android toolchain (tina4pascal setup android).
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }
[ -n "${TINA4_IOS_TEAM:-}" ] || { echo "FAIL: set TINA4_IOS_TEAM (signed iOS and Mac builds)"; exit 1; }
T="$(mktemp -d)"
# TINA4_TEST_KEEP=1 keeps the built artifacts (for mutation runs) and prints where
if [ -n "${TINA4_TEST_KEEP:-}" ]; then echo "keeping $T"; else trap 'rm -rf "${T:?}"' EXIT; fi
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; return 1; fi; }
# rcheck <target> [artifact] — run the check in the project; sets out + rc
rcheck() { out="$(cd "$P" && sh "$CLI" release check "$@" 2>&1)"; rc=$?; }
has()    { printf '%s\n' "$out" | grep -q "$1"; }
show()   { printf '%s\n' "$out" | sed 's/^/    | /'; }

xcrun swiftc -O "$ROOT/tests/cli/image-probe.swift" -o "$T/probe" 2>/dev/null || { echo "FAIL: probe did not build"; exit 1; }

# ---- fixture ----------------------------------------------------------------
P="$T/relcheck"; mkdir -p "$P/branding"
printf '<body><p>RELEASE-CHECK</p></body>\n' > "$P/app.html"
cat > "$P/main.pas" <<'PAS'
program relcheck;
{$mode delphi}{$H+}
uses SysUtils, Tina4App;
begin
  RunApp('Release Check', GetCurrentDir, 'app.html', '{}', '', 320, 240);
end.
PAS
"$T/probe" solid "$P/branding/icon.png" 40 160 90       # opaque green, unmistakable
# fixture <versionCode> [extra json lines, each ending in a comma]
fixture() {
  cat > "$P/tina4.json" <<EOF
{
  "name": "relcheck",
  "title": "Release Check",
  "bundleId": "com.tina4.tests.relcheck",
  "main": "main.pas",
  "icon": "branding/icon.png",
  ${2:-}
  "versionName": "1.2.0",
  "versionCode": $1,
  "androidTargetSdk": 36,
  "ios": { "team": "$TINA4_IOS_TEAM" },
  "macos": { "category": "public.app-category.developer-tools" }
}
EOF
}
CLEAN='"usesNonExemptEncryption": false,'

# ---- iOS ----------------------------------------------------------------------
echo "→ release ios with a compile error: the compiler's message is shown"
fixture 3 "$CLEAN"; cp "$P/main.pas" "$T/main.ok"
printf 'program relcheck;\nbegin\n  nonsense;\nend.\n' > "$P/main.pas"
out="$(cd "$P" && sh "$CLI" release ios 2>&1)"; rc=$?
check "compile error: release ios fails" '[ $rc -ne 0 ]'
check "compile error: the compiler's error is printed" 'has "Error: Identifier not found"' || show
cp "$T/main.ok" "$P/main.pas"; rm -rf "$P/build"

echo "→ release ios (signed IPA), then release check ios"
fixture 3 "$CLEAN"
rout="$(cd "$P" && sh "$CLI" release ios 2>&1)"; rrc=$?
IPA="$P/build/ios/relcheck.ipa"
check "release ios succeeds" '[ $rrc -eq 0 ] && [ -f "$IPA" ]' || printf '%s\n' "$rout" | tail -15
check "release ios runs the check itself" 'printf "%s\n" "$rout" | grep -q "release check ios: no problems"'
rcheck ios
check "clean IPA: exit 0" '[ $rc -eq 0 ]' || show
check "clean IPA: no ✗ lines" '! has "✗"'
check "clean IPA: names the version" 'has "1.2.0 (3)"'
check "clean IPA: Apple Distribution signature" 'has "Apple Distribution"'

fixture 4 "$CLEAN"; rcheck ios
check "build number differs from tina4.json: exit 1" '[ $rc -ne 0 ]'
check "build number differs: named" 'has "✗.*build number 3.*versionCode 4"' || show

fixture 3 "$CLEAN"' "backgroundModes": ["location"],'; rcheck ios
check "background mode missing from the app: named" 'has "✗.*background modes"' || show
check "background mode missing: exit 1" '[ $rc -ne 0 ]'

fixture 3 ''; rcheck ios
check "answer dropped from tina4.json after the build: mismatch named" 'has "✗.*ITSAppUsesNonExemptEncryption is .false.*not set"' || show
# neither the build nor tina4.json answers: a warning only (a copy without the key)
rm -rf "$T/ipa"; mkdir -p "$T/ipa"; ( cd "$T/ipa" && unzip -q "$IPA" )
APP="$(find "$T/ipa/Payload" -maxdepth 1 -name '*.app' | head -1)"
plutil -remove ITSAppUsesNonExemptEncryption "$APP/Info.plist"
( cd "$T/ipa" && zip -qr "$T/noanswer.ipa" Payload )
rcheck ios "$T/noanswer.ipa"
check "no answer anywhere: a warning naming usesNonExemptEncryption" 'has "!.*usesNonExemptEncryption"' || show
check "no answer anywhere: no ✗ for the key" '! has "✗.*ITSAppUsesNonExemptEncryption"'

fixture 3 '"usesNonExemptEncryption": true,'; rcheck ios
check "encryption answer differs: named" 'has "✗.*ITSAppUsesNonExemptEncryption"' || show

fixture 3 "$CLEAN"
"$T/probe" solid "$P/branding/icon.png" 200 30 30           # the source is now red
rcheck ios
check "icon differs from its source: named" 'has "✗.*icon"' || show
check "icon differs: exit 1" '[ $rc -ne 0 ]'
"$T/probe" solid "$P/branding/icon.png" 40 160 90           # back to green
rcheck ios
check "icon matches again: exit 0" '[ $rc -eq 0 ]' || show

# an empty purpose string, inside a copy of the IPA (this also breaks the seal)
rm -rf "$T/ipa"; mkdir -p "$T/ipa"; ( cd "$T/ipa" && unzip -q "$IPA" )
APP="$(find "$T/ipa/Payload" -maxdepth 1 -name '*.app' | head -1)"
KEY="$(plutil -convert xml1 -o - "$APP/Info.plist" | grep -oE 'NS[A-Za-z]+UsageDescription' | head -1)"
plutil -replace "$KEY" -string "" "$APP/Info.plist"
( cd "$T/ipa" && zip -qr "$T/empty-purpose.ipa" Payload )
rcheck ios "$T/empty-purpose.ipa"
check "the template has a purpose string to empty" '[ -n "$KEY" ]'
check "empty purpose string: named ($KEY)" '[ -n "$KEY" ] && has "✗.*$KEY"' || show
check "edited bundle: the signature is reported broken" 'has "✗.*signature"'

# the signature removed
rm -rf "$T/ipa"; mkdir -p "$T/ipa"; ( cd "$T/ipa" && unzip -q "$IPA" )
APP="$(find "$T/ipa/Payload" -maxdepth 1 -name '*.app' | head -1)"
codesign --remove-signature "$APP"
( cd "$T/ipa" && zip -qr "$T/unsigned.ipa" Payload )
rcheck ios "$T/unsigned.ipa"
check "unsigned IPA: not signed for distribution" 'has "✗.*not signed for distribution"' || show

# publish refuses before uploading anything
fixture 4 "$CLEAN"
out="$(cd "$P" && sh "$CLI" publish ios 2>&1)"; rc=$?
check "publish ios refuses a failing IPA" '[ $rc -ne 0 ] && has "release check"' || show
check "publish ios uploads nothing" '! has "uploading"'
fixture 3 "$CLEAN"

# a failed archive or export shows Xcode's own reason and the fix
echo "→ release ios for a team this Mac has no account for"
out="$(cd "$P" && TINA4_IOS_TEAM=ZZZZZZZZZZ sh "$CLI" release ios 2>&1)"; rc=$?
check "unknown team: release ios fails" '[ $rc -ne 0 ]'
check "unknown team: Xcode's own error lines are printed" 'has "^  .*error"' || show
check "unknown team: the fix names Xcode's Accounts settings" 'has "Settings → Accounts"' || show

# ---- macOS ---------------------------------------------------------------------
echo "→ release macos (signed .pkg), then release check macos"
rout="$(cd "$P" && sh "$CLI" release macos 2>&1)"; rrc=$?
PKG="$P/build/macos-store/relcheck.pkg"
check "release macos succeeds" '[ $rrc -eq 0 ] && [ -f "$PKG" ]' || printf '%s\n' "$rout" | tail -15
check "release macos runs the check itself" 'printf "%s\n" "$rout" | grep -q "release check macos: no problems"'
rcheck macos
check "clean pkg: exit 0" '[ $rc -eq 0 ]' || show
check "clean pkg: no ✗ lines" '! has "✗"'
check "clean pkg: App Sandbox on" 'has "App Sandbox"'

fixture 5 "$CLEAN"; rcheck macos
check "mac build number differs: named" 'has "✗.*build number 3.*versionCode 5"' || show
fixture 3 "$CLEAN"

"$T/probe" solid "$P/branding/icon.png" 200 30 30; rcheck macos
check "mac icon differs from its source: named" 'has "✗.*icon"' || show
"$T/probe" solid "$P/branding/icon.png" 40 160 90

# the bare .app is not what the Mac App Store takes
rout="$(cd "$P" && TINA4_MACOS_SIGN=adhoc sh "$CLI" release macos 2>&1)"
rcheck macos "$P/build/macos-store/Release Check.app"
check "a bare .app: the store needs the .pkg" 'has "✗.*\.pkg"' || show
check "ad-hoc signed app: not signed for distribution" 'has "✗.*not signed for distribution"'

# ---- Android ---------------------------------------------------------------------
echo "→ release android (signed AAB), then release check android"
KS="$T/upload.jks"
"${JAVA_HOME:+$JAVA_HOME/bin/}keytool" -genkeypair -noprompt -keystore "$KS" -storepass relcheck1 \
  -keypass relcheck1 -alias upload -dname "CN=Release Check,O=Tina4,C=ZA" -keyalg RSA \
  -keysize 2048 -validity 400 >/dev/null 2>&1
rout="$(cd "$P" && TINA4_KEYSTORE="$KS" TINA4_KEY_ALIAS=upload TINA4_KS_PASS=relcheck1 sh "$CLI" release android 2>&1)"; rrc=$?
AAB="$P/build/android/relcheck.aab"
check "release android succeeds" '[ $rrc -eq 0 ] && [ -f "$AAB" ]' || printf '%s\n' "$rout" | tail -15
check "release android runs the check itself" 'printf "%s\n" "$rout" | grep -q "release check android: no problems"'
rcheck android
check "clean AAB: exit 0" '[ $rc -eq 0 ]' || show
check "clean AAB: no ✗ lines" '! has "✗"'
check "clean AAB: lists the permissions" 'has "permissions"'

fixture 6 "$CLEAN"; rcheck android
check "versionCode differs: named" 'has "✗.*versionCode 3.*versionCode 6"' || show
fixture 3 "$CLEAN"

# target SDK below Google Play's minimum: a real build with the old default
sed -i.bak 's/"androidTargetSdk": 36/"androidTargetSdk": 34/' "$P/tina4.json" && rm -f "$P/tina4.json.bak"
rout="$(cd "$P" && TINA4_KEYSTORE="$KS" TINA4_KEY_ALIAS=upload TINA4_KS_PASS=relcheck1 sh "$CLI" release android 2>&1)"; rrc=$?
check "release android with targetSdk 34: fails on the check" '[ $rrc -ne 0 ]'
rcheck android
check "targetSdk 34: named with the Play minimum" 'has "✗.*targetSdkVersion 34.*36"' || show
fixture 3 "$CLEAN"
rout="$(cd "$P" && TINA4_KEYSTORE="$KS" TINA4_KEY_ALIAS=upload TINA4_KS_PASS=relcheck1 sh "$CLI" release android 2>&1)"

# signed with the debug key instead of the upload key
DKS="$T/debug.keystore"
"${JAVA_HOME:+$JAVA_HOME/bin/}keytool" -genkeypair -noprompt -keystore "$DKS" -storepass android \
  -keypass android -alias androiddebugkey -dname "CN=Android Debug,O=Android,C=US" \
  -keyalg RSA -keysize 2048 -validity 400 >/dev/null 2>&1
cp "$AAB" "$T/debug.aab"; zip -qd "$T/debug.aab" 'META-INF/*'
"${JAVA_HOME:+$JAVA_HOME/bin/}jarsigner" -keystore "$DKS" -storepass android "$T/debug.aab" androiddebugkey >/dev/null 2>&1
rcheck android "$T/debug.aab"
check "debug-signed AAB: named" 'has "✗.*debug key"' || show

cp "$AAB" "$T/unsigned.aab"; zip -qd "$T/unsigned.aab" 'META-INF/*'
rcheck android "$T/unsigned.aab"
check "unsigned AAB: named" 'has "✗.*not signed"' || show

fixture 6 "$CLEAN"
out="$(cd "$P" && sh "$CLI" publish android 2>&1)"; rc=$?
check "publish android refuses a failing AAB before asking for credentials" '[ $rc -ne 0 ] && has "release check" && ! has "TINA4_PLAY_JSON"' || show

echo "release check: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
