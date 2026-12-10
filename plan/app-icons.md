# App icons: a full-bleed default, and every build uses the right one

## Status: Done (approved 2026-12-10, merged 2026-12-10)

## Outcome
Every app built with tina4pascal shows a clean icon on every platform: its
own icon when the project has one, else the Tina4Pascal mark, full-bleed so
iOS and Android masking leaves no white ring. Tests compare the icon inside
each built app with its source.

## Found
- `branding/icon.png` is the logo with its own rounded corners and white haze,
  flattened onto white. iOS/Android mask it again: a white ring on the home
  screen of every app without its own icon (examples, new projects).
- `release macos`: no icon unless `macIcon` is set (generic icon in the store).
- `dev` (Mac dev bundle): `macIcon`, then `assets/icon.icns`, then the brand;
  a project's `icon` PNG is ignored, so the Mac shows the brand instead.
- The StoreKit test host (StoreHost) has no icon.
- Tests checked that an icon file exists, never which one.

## Changes
- [x] `branding/make-icon.sh`: crop the master to its artwork (centre 86%),
      no ImageMagick (sips, iconutil, and a small Swift step for the round
      Android mask and the multi-size .ico). Regenerate every derived asset.
- [x] One Mac icon rule for `dev` and `release macos`: `macIcon` (icns or
      png), else the project `icon` (or assets/icon.png), else the brand.
- [x] StoreHost: the brand icon (checked in tests/ios/test_storekit.sh).
- [x] Docs: TOOLING-DISTRIBUTION "App icons", MASTER.md.
- The example pages' tina4pascal-logo.png is left as is: it is shown inside a
  page, not masked as an icon (and was never this script's output).

## Tests (real builds)
- [x] `tests/cli/test_icons.sh` (33/33):
  - brand assets (master, iOS default, Android defaults, .icns, .ico) are
    opaque and full-bleed (corners are artwork, not white) and agree.
  - `release macos` of a fixture with only `"icon": png` → its icns is that
    png; with no icon at all → the brand icns.
  - `dev` bundle: the same two cases.
- [x] Android APK (test_android_billing with TINA4_TEST_APK=knights-move):
      launcher icon is the project's, 46/46. Not mutation-proven (each run
      builds three APKs).
- [x] Mutation: the old master → red (full-bleed, iOS, Android); the old
      `dev` rule → red (project icon ignored); StoreHost without its icon → red.
- [x] Full suites at HEAD: test all pass; compliance 225/0; raster 11/0;
      macos release 24/24; storekit iOS 4/4 + icon, macOS 4/4.

## Commits
- 256c0ee Icons: a full-bleed default, one Mac icon rule, built icons tested
