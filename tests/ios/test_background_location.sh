#!/bin/sh
# Background location on a physical iPhone (ADR-0021). A fixture app asks for
# background location at startup and prints the answer:
#   - built WITHOUT "location" in ios.backgroundModes: the answer is
#     "unavailable" with the reason, and the app keeps running (iOS raises an
#     exception if allowsBackgroundLocationUpdates is set without the mode);
#   - built WITH it: the answer is "started" and the app keeps running.
# Real signed device builds, no doubles. Needs a paired, unlocked iPhone and an
# Apple team (TINA4_IOS_TEAM) signed in to Xcode.
#   TINA4_IOS_TEAM=<team> sh tests/ios/test_background_location.sh
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
[ -n "${TINA4_IOS_TEAM:-}" ] || { echo "FAIL: set TINA4_IOS_TEAM (an Apple team signed in to Xcode)"; exit 1; }
UDID="$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /available|connected/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) {print $i; exit}}')"
[ -n "$UDID" ] || { echo "FAIL: no paired iPhone (xcrun devicectl list devices)"; exit 1; }
T="$(mktemp -d)"; BID="com.tina4.tests.bglocation"
trap 'xcrun devicectl device uninstall app --device "$UDID" "$BID" >/dev/null 2>&1; rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }

P="$T/bglocation"; mkdir -p "$P/src"
printf '<body><p>BG-LOCATION-PROBE</p></body>\n' > "$P/app.html"
cat > "$P/main.pas" <<'PAS'
program bglocation;
{$mode delphi}{$H+}
uses SysUtils, Tina4App;
begin
  RunApp('BG Location', GetCurrentDir, 'app.html', '{}', '', 320, 240);
end.
PAS
cat > "$P/src/BgProbe.pas" <<'PAS'
unit BgProbe;
{$mode delphi}{$H+}
interface
implementation
uses SysUtils, Tina4Capabilities, Tina4Location, Tina4LocationIOS;

procedure Answer(Status: TTina4CapabilityStatus; const Location: TTina4Location;
  const Error: string);
begin
  WriteLn('BGPROBE result=', Tina4CapabilityStatusName(Status), ' error=', Error);
  Flush(Output);
end;

var
  S: TTina4CapabilityStatus;
initialization
  Tina4SetLocationCallback(@Answer);
  S := Tina4LocationStartBackground;   // ask first: the reason prints from inside it
  WriteLn('BGPROBE status=', Tina4CapabilityStatusName(S));
  Flush(Output);
end.
PAS
fixture() { # fixture <ios object>
  cat > "$P/tina4.json" <<JSON
{
  "name": "bglocation",
  "title": "BG Location",
  "bundleId": "$BID",
  "main": "main.pas",
  "appUnits": ["BgProbe"],
  "ios": $1
}
JSON
}
# deploy, then run the app with its console attached for a few seconds; the
# app must still be running when the console is cut off
run() { # run <case name>
  out="$(cd "$P" && TINA4_IOS_TEAM="$TINA4_IOS_TEAM" sh "$CLI" deploy ios 2>&1)"; rc=$?
  [ $rc -eq 0 ] || printf '%s\n' "$out" | tail -8
  log="$T/console-$1.log"; : > "$log"
  xcrun devicectl device process launch --console --terminate-existing \
    --device "$UDID" "$BID" > "$log" 2>&1 &
  lpid=$!
  sleep 8
  alive=0; kill -0 "$lpid" 2>/dev/null && alive=1
  kill "$lpid" 2>/dev/null; wait "$lpid" 2>/dev/null
}

echo "→ no location background mode"
fixture '{"devices": "iphone"}'; run nomode
check "no mode: deploy ios succeeds"          '[ $rc -eq 0 ]'
check "no mode: the answer is unavailable"    'grep -q "BGPROBE status=unavailable" "$log"'
check "no mode: the page is told why"         'grep -q "BGPROBE result=unavailable error=background location not enabled" "$log"'
check "no mode: the app is still running"     '[ $alive -eq 1 ]'

echo "→ location background mode declared"
fixture '{"devices": "iphone", "backgroundModes": ["location"]}'; run withmode
check "with mode: deploy ios succeeds"        '[ $rc -eq 0 ]'
check "with mode: the answer is started"      'grep -q "BGPROBE status=started" "$log"'
check "with mode: the app is still running"   '[ $alive -eq 1 ]'

[ $fail -eq 0 ] || for f in "$T"/console-*.log; do echo "--- $(basename "$f")"; grep -v "^$" "$f" | tail -12; done
echo "background location: $pass passed, $fail failed"
[ $fail -eq 0 ]
