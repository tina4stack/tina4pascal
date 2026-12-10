#!/bin/sh
# App icons: the brand default is full-bleed (no white ring once iOS/Android
# mask it), and the icon inside each built Mac app is the project's own.
# Real files and real builds, no doubles. macOS with Xcode only.
#   sh tests/cli/test_icons.sh
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; CLI="$ROOT/tools/tina4pascal"
[ "$(uname -s)" = "Darwin" ] || { echo "FAIL: macOS only"; exit 1; }
command -v xcrun >/dev/null 2>&1 || { echo "FAIL: Xcode not installed"; exit 1; }
T="$(mktemp -d)"
trap 'rm -rf "${T:?}"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
check() { if eval "$2"; then ok; else bad "$1"; fi; }

# ---- image probe ----------------------------------------------------------
#   probe corners <img>       → "<min corner brightness 0-255> <has alpha 0|1>"
#     (the four corner patches, 2% in from each edge: white = a baked-in border)
#   probe diff <a> <b>        → mean absolute difference 0-255 at 64x64
#   probe alpha <img>         → fraction of fully transparent pixels (Mac shape)
xcrun swiftc -O "$ROOT/tests/cli/image-probe.swift" -o "$T/probe" 2>/dev/null || { echo "FAIL: probe did not build"; exit 1; }
P="$T/probe"
icns_png() { rm -rf "$T/x.iconset"; iconutil -c iconset "$1" -o "$T/x.iconset" 2>/dev/null
             f="$(ls -S "$T/x.iconset"/*.png 2>/dev/null | head -1)"; [ -n "$f" ] && cp "$f" "$2"; }

# ---- 1. the brand default: opaque, full-bleed, and the same art everywhere --
B="$ROOT/branding/icon.png"
cb="$("$P" corners "$B" | awk '{print $1}')"; ca="$("$P" corners "$B" | awk '{print $2}')"
check "brand master is full-bleed (corner brightness $cb, white is ~255)" '[ "$cb" -lt 225 ]'
check "brand master is opaque" '[ "$ca" = 0 ]'
IOS="$ROOT/ios/app/Assets.xcassets/AppIcon.appiconset/icon_1024.png"
cb="$("$P" corners "$IOS" | awk '{print $1}')"; ca="$("$P" corners "$IOS" | awk '{print $2}')"
check "iOS default icon is full-bleed ($cb)" '[ "$cb" -lt 225 ]'
check "iOS default icon is opaque" '[ "$ca" = 0 ]'
d="$("$P" diff "$B" "$IOS")"; check "iOS default icon is the brand master (diff $d)" "awk 'BEGIN{exit !($d < 4)}'"
for m in "$ROOT"/android/app/src/main/res/mipmap-*/ic_launcher.png; do
  cb="$("$P" corners "$m" | awk '{print $1}')"
  check "Android default $(basename "$(dirname "$m")") is full-bleed ($cb)" '[ "$cb" -lt 225 ]'
  d="$("$P" diff "$B" "$m")"; check "Android default $(basename "$(dirname "$m")") is the brand (diff $d)" "awk 'BEGIN{exit !($d < 12)}'"
done
icns_png "$ROOT/branding/AppIcon.icns" "$T/brand-mac.png"
a="$("$P" alpha "$T/brand-mac.png")"
check "brand Mac icon has the Mac shape: transparent margin ($a)" "awk 'BEGIN{exit !($a > 0.10 && $a < 0.45)}'"
sips -s format png "$ROOT/branding/icon.ico" --out "$T/ico.png" >/dev/null 2>&1
d="$("$P" diff "$B" "$T/ico.png")"; check "Windows .ico is the brand master (diff $d)" "awk 'BEGIN{exit !($d < 8)}'"

# ---- 2. Mac builds use the project's own icon --------------------------------
# a project icon: a solid green square (opaque, full-bleed), unmistakable
mkproj() {                                           # mkproj <dir> <tina4.json extra>
  mkdir -p "$1/branding"
  printf '{ "name": "%s", "title": "Icon Demo", "bundleId": "com.tina4.tests.%s", "main": "main.pas"%s }\n' \
    "$(basename "$1")" "$(basename "$1")" "$2" > "$1/tina4.json"
  printf 'program icondemo;\n{$mode delphi}\nbegin\nend.\n' > "$1/main.pas"
  printf '<body><p>icon demo</p></body>\n' > "$1/app.html"
}
MACOS=', "macos": { "category": "public.app-category.developer-tools" }'
mkproj "$T/withicon" ', "icon": "branding/icon.png"'"$MACOS"
"$P" solid "$T/withicon/branding/icon.png" 40 160 90
mkproj "$T/noicon" "$MACOS"

for kind in release dev; do
  for proj in withicon noicon; do
    if [ "$kind" = release ]; then
      ( cd "$T/$proj" && TINA4_MACOS_SIGN=adhoc "$CLI" release macos ) > "$T/$kind-$proj.log" 2>&1
      app="$(ls -d "$T/$proj/build/macos-store/"*.app 2>/dev/null | head -1)"
    else
      ( cd "$T/$proj" && "$CLI" dev . ) > "$T/$kind-$proj.log" 2>&1
      app="$ROOT/build/dev/$proj.app"
    fi
    icns="$app/Contents/Resources/AppIcon.icns"
    check "$kind $proj: AppIcon.icns in the bundle ($(tail -1 "$T/$kind-$proj.log"))" '[ -s "$icns" ]'
    check "$kind $proj: Info.plist names it" \
      '[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" "$app/Contents/Info.plist" 2>/dev/null)" = AppIcon ]'
    icns_png "$icns" "$T/$kind-$proj.png"
    if [ "$proj" = withicon ]; then ref="$T/withicon/branding/icon.png"; else ref="$T/brand-mac.png"; fi
    # compare the art inside the Mac shape: the centre, where shape and margin don't reach
    for f in "$T/$kind-$proj.png" "$ref"; do
      sips -z 1024 1024 "$f" --out "$f.mid.png" >/dev/null 2>&1; sips -c 560 560 "$f.mid.png" >/dev/null 2>&1; done
    d="$("$P" diff "$T/$kind-$proj.png.mid.png" "$ref.mid.png")"
    check "$kind $proj: the icon is $( [ "$proj" = withicon ] && echo "the project's" || echo "the brand's") (diff $d)" \
      "awk 'BEGIN{exit !($d >= 0 && $d < 10)}'"
    a="$("$P" alpha "$T/$kind-$proj.png")"
    check "$kind $proj: Mac shape, transparent margin ($a)" "awk 'BEGIN{exit !($a > 0.10 && $a < 0.45)}'"
  done
done

echo "icons: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
