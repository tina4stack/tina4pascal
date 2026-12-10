#!/bin/sh
# `tina4pascal record <android|ios>`: real screen recordings from real devices
# (no doubles). macOS with Xcode only.
#   sh tests/cli/test_record.sh            # ios + android
#   sh tests/cli/test_record.sh ios        # one platform
# ios needs an iPhone on a USB cable, unlocked and trusted. android needs a
# device or a running emulator (tina4pascal emulator android start).
# A platform with nothing attached FAILS: it is never skipped silently.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
command -v xcrun >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }
T="$(mktemp -d)"
trap 'rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }
PLATS="${*:-ios android}"

# ---- a probe that reads a video: duration, size, brightness ---------------
cat > "$T/probe.swift" <<'SWIFT'
import AVFoundation
// prints: <seconds> <width> <height> <mean brightness 0-255 of the middle frame>
let a = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let secs = CMTimeGetSeconds(a.duration)
guard let t = a.tracks(withMediaType: .video).first else { print("0 0 0 0"); exit(0) }
let s = t.naturalSize.applying(t.preferredTransform)
let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true
g.maximumSize = CGSize(width: 64, height: 64)
var mean = 0.0
if let img = try? g.copyCGImage(at: CMTime(seconds: secs / 2, preferredTimescale: 600), actualTime: nil) {
  let w = img.width, h = img.height
  var px = [UInt8](repeating: 0, count: w * h * 4)
  let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
  var sum = 0; for i in stride(from: 0, to: px.count, by: 4) { sum += Int(px[i]) + Int(px[i+1]) + Int(px[i+2]) }
  mean = Double(sum) / Double(w * h * 3)
}
print(String(format: "%.2f %d %d %.0f", secs, Int(abs(s.width)), Int(abs(s.height)), mean))
SWIFT
xcrun swiftc -O "$T/probe.swift" -o "$T/probe" 2>/dev/null || { echo "FAIL: probe did not build"; exit 1; }

# png size, to compare a recording's shape with the device's screenshot
pngsize() { sips -g pixelWidth -g pixelHeight "$1" 2>/dev/null | awk '/pixelWidth/{w=$2}/pixelHeight/{h=$2}END{print w, h}'; }

# a recording of <plat> is the device's screen: portrait, the screenshot's shape, not black
video_checks() {
  plat="$1"; f="$2"; lo="$3"; hi="$4"
  check "$plat: $f written" '[ -s "$f" ]'
  set -- $("$T/probe" "$f" 2>/dev/null); secs="${1:-0}"; vw="${2:-0}"; vh="${3:-0}"; lum="${4:-0}"
  check "$plat: duration $secs s within $lo-$hi" "awk 'BEGIN{exit !($secs >= $lo && $secs <= $hi)}'"
  check "$plat: portrait ($vw x $vh)" '[ "$vh" -gt "$vw" ]'
  set -- $(pngsize "$T/$plat.png"); sw="${1:-1}"; sh_="${2:-1}"
  # same aspect as the screenshot (within 4%): the SCREEN, not a camera
  check "$plat: aspect matches the screenshot ($vw x $vh vs $sw x $sh_)" \
    "awk 'BEGIN{if($vh==0)exit 1; a=$vw/$vh; b=$sw/$sh_; d=a-b; if(d<0)d=-d; exit !(d/b < 0.04)}'"
  check "$plat: not a black frame (mean $lum)" '[ "${lum%.*}" -gt 8 ]'
}

for plat in $PLATS; do
  case "$plat" in
    ios)
      if ! xcrun devicectl list devices 2>/dev/null | grep -iE 'connected' | grep -iq 'iphone\|ipad' \
         || ! system_profiler SPUSBHostDataType 2>/dev/null | grep -iq 'iphone\|ipad'; then
        bad "ios: no iPhone/iPad on a USB cable (unlock it and tap Trust)"; continue
      fi
      "$CLI" screenshot ios "$T/ios.png" >/dev/null 2>&1
      check "ios: reference screenshot" '[ -s "$T/ios.png" ]'

      # 1. a fixed-length recording
      "$CLI" record ios "$T/ios.mp4" --duration 4 > "$T/out.txt" 2>&1; rc=$?
      check "ios: record --duration exits 0 ($(tail -1 "$T/out.txt"))" '[ $rc -eq 0 ]'
      # the PHONE, never a booted simulator (an 8-16 UDID once fell through to one)
      sims="$(xcrun simctl list devices booted 2>/dev/null | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}')"
      check "ios: recorded a physical device, not a simulator ($(head -1 "$T/out.txt"))" \
        '! printf "%s\n" "$sims" | grep -q . || ! grep -qF "$sims" "$T/out.txt"'
      video_checks ios "$T/ios.mp4" 3 6

      # 2. open-ended, ended by `record stop`
      "$CLI" record ios "$T/ios-stop.mp4" > "$T/out2.txt" 2>&1 & rp=$!
      sleep 7; "$CLI" record stop > "$T/stop.txt" 2>&1; src=$?
      wait "$rp"; rc=$?
      check "ios: record stop exits 0 ($(tail -1 "$T/stop.txt"))" '[ $src -eq 0 ]'
      check "ios: stopped recording exits 0 ($(tail -1 "$T/out2.txt"))" '[ $rc -eq 0 ]'
      video_checks ios "$T/ios-stop.mp4" 2 9

      # 3. a device that is not there: a clear failure, no file
      TINA4_RECORD_DEVICE=no-such-device "$CLI" record ios "$T/none.mp4" --duration 2 > "$T/out3.txt" 2>&1; rc=$?
      check "ios: unknown device fails" '[ $rc -ne 0 ]'
      check "ios: unknown device is named" 'grep -q "no-such-device" "$T/out3.txt"'
      check "ios: unknown device writes nothing" '[ ! -e "$T/none.mp4" ]' ;;
    android)
      if ! adb devices 2>/dev/null | grep -qw device; then
        bad "android: no device or emulator (tina4pascal emulator android start)"; continue
      fi
      # Android's recorder writes a frame only when the screen changes: keep it
      # moving (a scrolling Settings list), the way a person using the app would
      adb shell am start -a android.settings.SETTINGS >/dev/null 2>&1; sleep 2
      motion() { i=0; while [ $i -lt 14 ]; do
        adb shell input swipe 540 1800 540 700 300 >/dev/null 2>&1
        adb shell input swipe 540 700 540 1800 300 >/dev/null 2>&1; i=$((i + 1)); done; }
      "$CLI" screenshot android "$T/android.png" >/dev/null 2>&1
      check "android: reference screenshot" '[ -s "$T/android.png" ]'

      motion & mp=$!
      "$CLI" record android "$T/android.mp4" --duration 4 > "$T/out.txt" 2>&1; rc=$?
      kill "$mp" 2>/dev/null; wait "$mp" 2>/dev/null
      check "android: record --duration exits 0 ($(tail -1 "$T/out.txt"))" '[ $rc -eq 0 ]'
      video_checks android "$T/android.mp4" 3 6

      motion & mp=$!
      "$CLI" record android "$T/android-stop.mp4" > "$T/out2.txt" 2>&1 & rp=$!
      sleep 7; "$CLI" record stop > "$T/stop.txt" 2>&1; src=$?
      wait "$rp"; rc=$?
      kill "$mp" 2>/dev/null; wait "$mp" 2>/dev/null
      check "android: record stop exits 0 ($(tail -1 "$T/stop.txt"))" '[ $src -eq 0 ]'
      check "android: stopped recording exits 0 ($(tail -1 "$T/out2.txt"))" '[ $rc -eq 0 ]'
      video_checks android "$T/android-stop.mp4" 2 9

      ANDROID_SERIAL=emulator-5999 "$CLI" record android "$T/none.mp4" --duration 2 > "$T/out3.txt" 2>&1; rc=$?
      check "android: unknown device fails" '[ $rc -ne 0 ]'
      check "android: unknown device writes nothing" '[ ! -e "$T/none.mp4" ]' ;;
    *) bad "unknown platform $plat" ;;
  esac
done

# usage errors need no device
"$CLI" record > "$T/u.txt" 2>&1; rc=$?
check "record without a platform fails" '[ $rc -ne 0 ]'
check "record without a platform shows usage" 'grep -q "record <android|ios>" "$T/u.txt"'
"$CLI" record stop > "$T/s.txt" 2>&1; rc=$?
check "record stop with nothing running says so" 'grep -qi "no recording" "$T/s.txt"'

echo "record: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
