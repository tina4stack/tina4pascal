#!/usr/bin/env bash
# Build the Tina4Pascal app icon for every platform from the master logo
# branding/icon-source.webp (the flamingo + cheetah neon mark).
#   master  → branding/icon.png (1024² opaque, FULL-BLEED: the logo's own rounded
#             corners and white haze are cropped off, centre 86%, so iOS and
#             Android can apply their mask without leaving a white ring)
#   macOS   → branding/AppIcon.icns (the art in the macOS rounded-square shape)
#   Windows → branding/icon.ico (16–256 multi-size)
#   iOS     → ios/app/Assets.xcassets/AppIcon.appiconset/icon_1024.png
#   Android → res/mipmap-*/ic_launcher.png (square) + ic_launcher_round.png (circle)
#   (the example pages' tina4pascal-logo.png is the whole logo, made apart from
#   this script: it sits inside a page, it is not an app icon)
#
# macOS only (sips, iconutil, swiftc via Xcode). Re-run after replacing
# branding/icon-source.webp to refresh every derived asset from one source.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"; OUT="$ROOT/branding"
SRC="$OUT/icon-source.webp"
CROP="${CROP:-86}"
[ -f "$SRC" ] || { echo "missing $SRC"; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
xcrun swiftc -O "$ROOT/tools/icon-tool.swift" -o "$TMP/icon-tool" 2>/dev/null
IT="$TMP/icon-tool"

# 1) master 1024², opaque, full-bleed
"$IT" square "$SRC" "$OUT/icon.png" "$CROP" 1024
echo "✓ master branding/icon.png (centre $CROP%)"

# 2) macOS .icns (shaped)
"$IT" icns "$OUT/icon.png" "$OUT/AppIcon.icns"
echo "✓ macOS  branding/AppIcon.icns"

# 3) Windows .ico
"$IT" ico "$OUT/icon.png" "$OUT/icon.ico"
echo "✓ Windows branding/icon.ico"

# 4) iOS (square fill; iOS applies its own mask)
cp "$OUT/icon.png" "$ROOT/ios/app/Assets.xcassets/AppIcon.appiconset/icon_1024.png"
cp "$OUT/icon.png" "$ROOT/tests/ios/storekit/Host/Assets.xcassets/AppIcon.appiconset/icon_1024.png"
echo "✓ iOS    icon_1024.png"

# 5) Android mipmaps (square + round)
for e in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  dir="${e%%:*}"; px="${e##*:}"; base="$ROOT/android/app/src/main/res/mipmap-$dir"
  [ -d "$base" ] || continue
  "$IT" square "$OUT/icon.png" "$base/ic_launcher.png" 100 "$px"
  "$IT" round  "$OUT/icon.png" "$base/ic_launcher_round.png" "$px"
done
echo "✓ Android mipmap-*/ic_launcher(.png/_round.png)"

echo "done."
