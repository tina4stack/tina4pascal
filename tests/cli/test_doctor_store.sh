#!/bin/sh
# `tina4pascal doctor` → "Store access": the Android upload key, the Play
# service-account file and the App Store Connect key, each set up for real
# (keytool keystores, an EC key, a live request to App Store Connect). No doubles.
#   sh tests/cli/test_doctor_store.sh
# Needs: a JDK, openssl, python3, and the network (one request to Apple).
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
T="$(mktemp -d)"
trap 'rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; return 1; fi; }
has()   { printf '%s\n' "$out" | grep -q "$1"; }
show()  { printf '%s\n' "$out" | sed -n '/Store access/,$p' | sed 's/^/    | /'; }
# doctor with exactly the given store variables (the caller's are cleared)
doc() { out="$(env -u TINA4_KEYSTORE -u TINA4_KEY_ALIAS -u TINA4_KS_PASS -u TINA4_PLAY_JSON \
  -u TINA4_ASC_KEY_ID -u TINA4_ASC_ISSUER -u TINA4_ASC_KEY "$@" sh "$CLI" doctor 2>&1)"; }
KT="${JAVA_HOME:+$JAVA_HOME/bin/}keytool"

"$KT" -genkeypair -noprompt -keystore "$T/upload.jks" -storepass doctor12 -keypass doctor12 \
  -alias upload -dname "CN=Doctor,O=Tina4,C=ZA" -keyalg RSA -keysize 2048 -validity 30 >/dev/null 2>&1
check "test keystore made" '[ -f "$T/upload.jks" ]'

echo "→ nothing set"
doc
check "doctor has a Store access section" 'has "Store access"' || show
check "no keystore: says release android needs one" 'has "TINA4_KEYSTORE not set"' || show
check "no Play key: says publish android needs one" 'has "TINA4_PLAY_JSON not set"'
check "Apple: an Xcode account (listed, not proven) or none, never silent" \
  'has "listed in Xcode, not proven" || has "no account in Xcode"' || show

echo "→ upload key"
doc TINA4_KEYSTORE="$T/upload.jks" TINA4_KEY_ALIAS=upload TINA4_KS_PASS=doctor12
check "good keystore and alias: ✓" 'has "✓.*upload key: alias upload in upload.jks"' || show
doc TINA4_KEYSTORE="$T/upload.jks" TINA4_KEY_ALIAS=nosuch TINA4_KS_PASS=doctor12
check "wrong alias: ✗ named" 'has "✗.*no alias nosuch"' || show
doc TINA4_KEYSTORE="$T/upload.jks" TINA4_KEY_ALIAS=upload TINA4_KS_PASS=wrongpass
check "wrong password: ✗ named" 'has "✗.*TINA4_KS_PASS is wrong"' || show
doc TINA4_KEYSTORE="$T/missing.jks" TINA4_KEY_ALIAS=upload TINA4_KS_PASS=doctor12
check "missing keystore file: ✗ named" 'has "✗.*missing.jks is not readable"' || show
doc TINA4_KEYSTORE="$T/upload.jks"
check "keystore without alias/password: ✗ named" 'has "✗.*set TINA4_KEY_ALIAS and TINA4_KS_PASS"' || show

echo "→ Play service-account file"
openssl genrsa -out "$T/sa.pem" 2048 2>/dev/null
python3 -c 'import json,sys; json.dump({"type":"service_account","client_email":"doctor@tina4-test.iam.gserviceaccount.com","private_key":open(sys.argv[1]).read()}, open(sys.argv[2],"w"))' "$T/sa.pem" "$T/sa.json"
doc TINA4_PLAY_JSON="$T/sa.json"
check "service-account file: ✓ with its email" 'has "✓.*Play service account doctor@tina4-test"' || show
printf '{"client_email": "x@y"}' > "$T/nokey.json"
doc TINA4_PLAY_JSON="$T/nokey.json"
check "service-account file without a key: ✗" 'has "✗.*TINA4_PLAY_JSON"' || show
doc TINA4_PLAY_JSON="$T/none.json"
check "missing service-account file: ✗" 'has "✗.*TINA4_PLAY_JSON"' || show

echo "→ App Store Connect key (a real request to Apple)"
openssl ecparam -name prime256v1 -genkey -noout -out "$T/ec.pem" 2>/dev/null
openssl pkcs8 -topk8 -nocrypt -in "$T/ec.pem" -out "$T/AuthKey_TEST000000.p8" 2>/dev/null
doc TINA4_ASC_KEY_ID=TEST000000 TINA4_ASC_ISSUER=00000000-0000-0000-0000-000000000000 TINA4_ASC_KEY="$T/AuthKey_TEST000000.p8"
check "a key Apple does not know: refused (HTTP 401)" 'has "✗.*refused key TEST000000 (HTTP 401)"' || show
doc TINA4_ASC_KEY_ID=TEST000000 TINA4_ASC_KEY="$T/AuthKey_TEST000000.p8"
check "key id without issuer: ✗ named" 'has "✗.*set TINA4_ASC_ISSUER"' || show
doc TINA4_ASC_KEY_ID=TEST000000 TINA4_ASC_ISSUER=x TINA4_ASC_KEY="$T/none.p8"
check "missing key file: ✗ named" 'has "✗.*none.p8 is not readable"' || show
cp "$T/sa.pem" "$T/rsa.p8"
doc TINA4_ASC_KEY_ID=TEST000000 TINA4_ASC_ISSUER=x TINA4_ASC_KEY="$T/rsa.p8"
check "an RSA key instead of the EC .p8: ✗ named" 'has "✗.*not an EC private key"' || show

echo "doctor store: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
