#!/bin/sh
# Store SDK build plumbing (ADR-0018): pinned Maven fetch, manifest merge, and
# pay-for-what-you-use gating for Google Play and the Amazon Appstore.
#   sh tests/cli/test_android_billing.sh            # fast checks (no Android SDK needed)
#   TINA4_TEST_APK=<project dir> sh tests/cli/...   # + build that project's APKs (Play,
#                                                   #   Amazon, no products) and inspect them
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
T="$(mktemp -d)"; trap 'rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }
sha() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }

# ---- 1. maven-fetch: verified download, checksum rejection, tamper repair ----
repo="$T/repo"; mkdir -p "$repo/org/demo/lib/1.0"
printf 'genuine artifact' > "$repo/org/demo/lib/1.0/lib-1.0.jar"
good="$(sha "$repo/org/demo/lib/1.0/lib-1.0.jar")"
export TINA4_MAVEN="$T/cache" TINA4_MAVEN_REPOS="file://$repo"
cached="$T/cache/org/demo/lib/1.0/lib-1.0.jar"

printf '# test\norg.demo:lib:1.0:jar:%s\n' "$good" > "$T/good.lock"
out="$(sh "$CLI" maven-fetch "$T/good.lock" 2>&1)"; rc=$?
check "good lock fetches"            '[ $rc -eq 0 ] && [ -f "$cached" ]'
check "good lock prints the path"    'printf "%s" "$out" | grep -q "lib-1.0.jar"'

rm -rf "${T:?}/cache"
printf 'org.demo:lib:1.0:jar:%064d\n' 0 > "$T/bad.lock"
out="$(sh "$CLI" maven-fetch "$T/bad.lock" 2>&1)"; rc=$?
check "wrong checksum fails"         '[ $rc -ne 0 ]'
check "wrong checksum is reported"   'printf "%s" "$out" | grep -q "CHECKSUM MISMATCH"'
check "rejected file not cached"     '[ ! -f "$cached" ] && [ ! -f "$cached.part" ]'

sh "$CLI" maven-fetch "$T/good.lock" >/dev/null 2>&1
printf 'tampered' > "$cached"
sh "$CLI" maven-fetch "$T/good.lock" >/dev/null 2>&1; rc=$?
check "tampered cache is re-fetched" '[ $rc -eq 0 ] && [ "$(sha "$cached")" = "$good" ]'

printf 'org.demo:missing:9:jar:%s\n' "$good" > "$T/missing.lock"
sh "$CLI" maven-fetch "$T/missing.lock" >/dev/null 2>&1; rc=$?
check "missing artifact fails"       '[ $rc -ne 0 ]'

for st in play amazon; do
  L="$ROOT/android/stores/$st/deps.lock"
  check "$st lock is pinned"         '[ "$(grep -vc "^#" "$L")" -gt 0 ] && ! grep -v "^#" "$L" | grep -qvE "^[^:]+:[^:]+:[^:]+:(aar|jar):[0-9a-f]{64}$"'
  check "$st has its Tina4Billing"   '[ -f "$ROOT/android/stores/$st/java/com/tina4/pascal/Tina4Billing.java" ]'
done
check "amazon manifest fragment"     'grep -q "com.amazon.device.iap.ResponseReceiver" "$ROOT/android/stores/amazon/AndroidManifest.xml"'

# an unknown store name stops the build before any compiling
mkdir -p "$T/proj"; printf '{"name":"x","main":"app.pas"}' > "$T/proj/tina4.json"; : > "$T/proj/app.pas"
out="$(cd "$T/proj" && TINA4_ANDROID_STORE=bogus sh "$CLI" build android 2>&1)"; rc=$?
check "unknown store rejected"       '[ $rc -ne 0 ] && printf "%s" "$out" | grep -q "unknown android store"'

# ---- 2. manifest-merge ----------------------------------------------------
cat > "$T/app.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.tina4.pascal">
    <uses-permission android:name="android.permission.INTERNET" />
    <application android:label="App" android:appComponentFactory="app.Factory">
        <activity android:name="com.tina4.pascal.MainActivity" android:exported="true" />
    </application>
</manifest>
EOF
cat > "$T/lib1.xml" <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools" package="org.demo.one">
    <uses-sdk android:minSdkVersion="23" />
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="com.android.vending.BILLING" />
    <uses-permission android:name="android.permission.OLD" android:maxSdkVersion="18" />
    <queries><intent><action android:name="demo.BIND" /></intent></queries>
    <application android:appComponentFactory="lib.Factory" android:allowBackup="false">
        <meta-data android:name="demo.version" android:value="8" />
        <service android:name="demo.Svc" android:exported="false" />
        <provider android:name="demo.Prov" android:authorities="${applicationId}.demo" tools:replace="android:authorities" />
        <activity android:name="demo.Gone" tools:node="remove" />
    </application>
</manifest>
EOF
cat > "$T/lib2.xml" <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="org.demo.two">
    <uses-sdk android:minSdkVersion="19" />
    <uses-permission android:name="com.android.vending.BILLING" />
    <queries><intent><action android:name="demo.BIND" /></intent></queries>
    <application>
        <service android:name="demo.Svc"><meta-data android:name="demo.child" android:value="x" /></service>
    </application>
</manifest>
EOF
m="$(printf '%s\n%s\n' "$T/lib1.xml" "$T/lib2.xml" | python3 "$ROOT/tools/manifest-merge.py" "$T/app.xml" za.example.app)"; rc=$?
x="$(cat "$T/app.xml")"
cnt() { printf '%s' "$x" | grep -o "$1" | wc -l | tr -d ' '; }
check "merge succeeds"                   '[ $rc -eq 0 ]'
check "prints highest library minSdk"    '[ "$m" = 23 ]'
check "library permission added once"    '[ "$(cnt com.android.vending.BILLING)" = 1 ]'
check "existing permission not doubled"  '[ "$(cnt android.permission.INTERNET)" = 1 ]'
check "maxSdk-scoped permission skipped" '[ "$(cnt android.permission.OLD)" = 0 ]'
check "queries merged once"              '[ "$(cnt demo.BIND)" = 1 ]'
check "meta-data merged"                 '[ "$(cnt demo.version)" = 1 ]'
check "applicationId substituted"        'printf "%s" "$x" | grep -q "za.example.app.demo" && [ "$(cnt applicationId)" = 0 ]'
check "tools:node=remove skipped"        '[ "$(cnt demo.Gone)" = 0 ]'
check "tools attributes dropped"         '[ "$(cnt tools:)" = 0 ]'
check "duplicate service merged"         '[ "$(cnt demo.Svc)" = 1 ] && [ "$(cnt demo.child)" = 1 ]'
check "app attribute wins"               '[ "$(cnt app.Factory)" = 1 ] && [ "$(cnt lib.Factory)" = 0 ]'
check "missing app attribute added"      'printf "%s" "$x" | grep -q "allowBackup=\"false\""'
check "host activity kept"               '[ "$(cnt MainActivity)" = 1 ]'

# ---- 3. gating: an app that sells nothing carries nothing (opt-in, slow) ---
if [ -n "${TINA4_TEST_APK:-}" ]; then
  unset TINA4_MAVEN TINA4_MAVEN_REPOS     # real Google Maven + the shared cache
  BT="$(dirname "$(command -v aapt2 2>/dev/null || find /opt/homebrew/share "$HOME/Library/Android" -name aapt2 -type f 2>/dev/null | head -1)")"
  build() { # build <dir> [target] → path of its apk
    ( cd "$1" && ABIS=arm64-v8a sh "$CLI" build "${2:-android}" >/dev/null 2>&1 ) || return 1
    case "${2:-android}" in
      amazon) ls "$1"/build/android/*-amazon.apk | head -1 ;;
      *)      ls "$1"/build/android/*.apk | grep -v -- '-wear\|-amazon' | head -1 ;;
    esac
  }
  sdk() { "$BT/aapt2" dump badging "$1" | sed -n "s/^minSdkVersion:'\([0-9]*\)'/\1/p"; }
  man() { "$BT/aapt2" dump xmltree --file AndroidManifest.xml "$1"; }
  classes() { unzip -p "$1" 'classes*.dex' > "$T/c.dex"; "$BT/dexdump" "$T/c.dex" | grep "Class descriptor"; }
  sells="$T/sells"; none="$T/none"
  for d in "$sells" "$none"; do mkdir -p "$d"; ( cd "$TINA4_TEST_APK" && tar cf - --exclude build . ) | ( cd "$d" && tar xf - ); done
  python3 - "$sells/tina4.json" "$none/tina4.json" <<'EOF'
import json, sys
s = json.load(open(sys.argv[1])); s['store'] = {'products': [{'id': 'demo_unlock'}]}
json.dump(s, open(sys.argv[1], 'w'))
n = json.load(open(sys.argv[2])); n.pop('store', None)
json.dump(n, open(sys.argv[2], 'w'))
EOF
  mkdir -p "$sells/android"; printf -- '-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----\n' > "$sells/android/AppstoreAuthenticationKey.pem"
  a1="$(build "$sells")"; a2="$(build "$none")"; a3="$(build "$sells" amazon)"
  check "selling APK builds"                 '[ -f "$a1" ]'
  check "plain APK builds"                   '[ -f "$a2" ]'
  check "selling APK has Billing + bridge"   'classes "$a1" | grep -q "Lcom/android/billingclient/api/BillingClient;" && classes "$a1" | grep -q "Lcom/tina4/pascal/Tina4Billing;"'
  check "plain APK has no Billing/gms/androidx" '! classes "$a2" | grep -qE "billingclient|google/android/gms|androidx|Tina4Billing"'
  check "plain manifest has no billing"      '! "$BT/aapt2" dump xmltree --file AndroidManifest.xml "$a2" | grep -qiE "billing|gms"'
  check "selling manifest has billing"       '"$BT/aapt2" dump xmltree --file AndroidManifest.xml "$a1" | grep -q "com.android.vending.BILLING"'
  check "plain .so has no billing natives"   '! grep -q Tina4Billing "$none/build/android/host/jni/app_exports.inc"'
  check "selling .so exports billing natives" 'grep -q Tina4Billing_nativeOwned "$sells/build/android/host/jni/app_exports.inc"'
  check "Play APK has no Amazon classes"     '! classes "$a1" | grep -q "Lcom/amazon/"'
  check "Play APK has no Amazon key"         '! unzip -l "$a1" | grep -q AppstoreAuthenticationKey'
  check "Amazon APK builds beside Play's"    '[ -f "$a3" ] && [ -f "$a1" ] && [ "$a3" != "$a1" ]'
  check "Amazon APK has IAP + bridge"        'classes "$a3" | grep -q "Lcom/amazon/device/iap/PurchasingService;" && classes "$a3" | grep -q "Lcom/tina4/pascal/Tina4Billing;"'
  check "Amazon APK has no Play/gms/androidx" '! classes "$a3" | grep -qE "billingclient|google/android/gms|androidx"'
  check "Amazon receiver + queries merged"   'man "$a3" | grep -q "com.amazon.device.iap.ResponseReceiver" && man "$a3" | grep -q "com.amazon.inapp.purchasing.Permission.NOTIFY" && man "$a3" | grep -q "com.amazon.venezia"'
  check "Amazon APK has no Play permission"  '! man "$a3" | grep -q "com.android.vending.BILLING"'
  check "Amazon key shipped as an asset"     'unzip -l "$a3" | grep -q "assets/AppstoreAuthenticationKey.pem"'
  check "Amazon keeps the app minSdk"        '[ "$(sdk "$a3")" = "$(sdk "$a2")" ]'
  check "Play raises minSdk to 23"           '[ "$(sdk "$a1")" -ge 23 ]'
  # the launcher icon in the APK is the project's own (its android/res, else its icon)
  xcrun swiftc -O "$ROOT/tests/cli/image-probe.swift" -o "$T/probe" 2>/dev/null
  apkicon="$(unzip -l "$a2" | awk '{print $4}' | grep -E 'mipmap-xxxhdpi[^/]*/ic_launcher\.png$' | head -1)"
  unzip -p "$a2" "$apkicon" > "$T/apk-icon.png" 2>/dev/null
  if [ -f "$none/android/res/mipmap-xxxhdpi/ic_launcher.png" ]; then ref="$none/android/res/mipmap-xxxhdpi/ic_launcher.png"
  else ref="$none/$(cd "$none" && sed -n 's/.*"icon"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' tina4.json | head -1)"; fi
  d="$("$T/probe" diff "$T/apk-icon.png" "$ref" 2>/dev/null)"
  check "APK launcher icon is the project's ($apkicon, diff $d)" "awk 'BEGIN{exit !(\"$d\" != \"\" && $d >= 0 && $d < 12)}'"
fi

echo "android billing: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
