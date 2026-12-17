#!/bin/sh
# `tina4pascal store screenshots`: exact-size store screens from scenes in
# tina4.json, rendered by a real headless macOS build of a fixture (no doubles).
#   sh tests/cli/test_store_screenshots.sh
# macOS with Xcode only.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
T="$(mktemp -d)"
trap 'rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; return 1; fi; }
has()   { printf '%s\n' "$out" | grep -q "$1"; }
show()  { printf '%s\n' "$out" | tail -12 | sed 's/^/    | /'; }
run()   { out="$(cd "$P" && sh "$CLI" "$@" 2>&1)"; rc=$?; }
px()    { sips -g "pixel$2" "$1" 2>/dev/null | awk -v k="pixel$2:" '$1==k{print $2}'; }
xcrun swiftc -O "$ROOT/tests/cli/image-probe.swift" -o "$T/probe" 2>/dev/null || { echo "FAIL: probe did not build"; exit 1; }

P="$T/shots"; mkdir -p "$P"
# a big text field at the top: typing into it changes the picture a lot
cat > "$P/app.html" <<'HTML'
<body style="margin:0;background:#ffffff">
  <input id="f" style="display:block;width:100%;height:120px;font:64px sans-serif;border:0;background:#ffffff;color:#000000">
  <div style="height:200px;background:#2a7a50"></div>
</body>
HTML
cat > "$P/main.pas" <<'PAS'
program shots;
{$mode delphi}{$H+}
uses SysUtils, Tina4App;
begin
  RunApp('Shots', GetCurrentDir, 'app.html', '{}', '', 320, 240);
end.
PAS
json() { printf '{ "name": "shots", "main": "main.pas"%s }\n' "$1" > "$P/tina4.json"; }

echo "→ no scenes in tina4.json"
json ''
run store screenshots iphone
check "no scenes: fails" '[ $rc -ne 0 ]'
check "no scenes: says what to add" 'has "store.*screenshots.*name"' || show

json ', "store": { "screenshots": [
  { "name": "01-plain", "script": [] },
  { "name": "02-typed", "script": ["click 100 50", "key WWWWW"] } ] }'

echo "→ bad target and unknown scene"
run store screenshots watch
check "unknown target: named" '[ $rc -ne 0 ] && has "unknown target watch"' || show
run store screenshots iphone 03-missing
check "unknown scene: named" '[ $rc -ne 0 ] && has "no scene named 03-missing"' || show

echo "→ store screenshots all"
run store screenshots all
check "all targets: succeeds" '[ $rc -eq 0 ]' || show
for t in "iphone 1320 2868" "ipad 2064 2752" "mac 2880 1800" "android 1080 2160"; do
  set -- $t; tg="$1"; ww="$2"; hh="$3"
  for n in 01-plain 02-typed; do
    f="$P/store/screenshots/$tg/$n.png"
    check "$tg/$n is ${ww}×${hh} (got $(px "$f" Width)×$(px "$f" Height))" \
      '[ "$(px "$f" Width)" = "$ww" ] && [ "$(px "$f" Height)" = "$hh" ]'
  done
done
d="$("$T/probe" diff "$P/store/screenshots/iphone/01-plain.png" "$P/store/screenshots/iphone/02-typed.png")"
check "the scene's script ran: typed differs from plain (diff $d)" "awk 'BEGIN{exit !($d > 0.5)}'"
# the 3x picture is the rendered page (white field on top), not an empty bitmap
c="$("$T/probe" corners "$P/store/screenshots/iphone/01-plain.png" | awk '{print $1}')"
check "iphone 01-plain: white top corners (brightness $c)" '[ "$c" -ge 200 ] 2>/dev/null'

echo "→ one target, one scene"
rm -rf "$P/store"
run store screenshots android 02-typed
check "one scene: succeeds" '[ $rc -eq 0 ]' || show
check "one scene: only that file" '[ -f "$P/store/screenshots/android/02-typed.png" ] && [ ! -e "$P/store/screenshots/android/01-plain.png" ] && [ ! -d "$P/store/screenshots/iphone" ]'

echo "store screenshots: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
