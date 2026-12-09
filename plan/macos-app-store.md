# Task: release a tina4pascal app on the Mac App Store

**Outcome:** a tina4pascal project can ship to the Mac App Store with the same
two commands it uses for iOS: `tina4pascal release macos` builds a signed,
sandboxed `.app` and installer package, and `tina4pascal publish macos` uploads
it. Its purchases go through real StoreKit 2, the same `Tina4Store.swift` the
iOS host uses. First user: Knight's Tour ($1.99 `unlock_all`, Apple Silicon).

Today `build macos` produces a bare executable whose purchases use the local
file adapter (Buy unlocks without paying). That is right for development and
tests, and wrong for a store build, so the store build must never ship it.

## Acceptance criteria
1. `release macos` in a project with `"store"` products produces
   `build/macos/<Name>.app` and `build/macos/<name>.pkg`, signed for the
   Mac App Store, with App Sandbox on.
2. The store build's purchases use StoreKit 2 (`Tina4PurchasesIOS` bridge plus
   `Tina4Store.swift` linked in). The local-file adapter is not in it.
3. `build macos` / `run` / headless tests still use the local adapter
   (no regression for development).
4. Info.plist carries the bundle id, version (`versionName`), build number,
   category, minimum macOS (12.0, the StoreKit 2 floor) and the `macIcon`.
5. `publish macos` uploads the package to App Store Connect with the Xcode
   account, or with `TINA4_ASC_KEY_ID` like iOS.
6. No certificates are created by hand: signing goes through Xcode's
   automatic (cloud-managed) signing, as `release ios` does. If Apple's tools
   cannot sign a hand-assembled archive, the fallback (an xcodegen macOS host
   project) is decided in this plan before building it.

## Scope
- [x] Spike: an FPC-built `.app` in a hand-made `.xcarchive` exports with
      `xcodebuild -exportArchive -allowProvisioningUpdates` (2026-12-09): app
      signed "Apple Distribution", pkg signed "3rd Party Mac Developer
      Installer", Mac Team Store profile embedded, App Sandbox kept. No
      hand-made certificates; the xcodegen fallback is not needed. The
      sandboxed app launched; HOME is its container, so saving works.
- [x] (was) Spike first (decides the signing route): hand-assemble an `.xcarchive`
      around an FPC-built `.app`, export it with
      `xcodebuild -exportArchive -allowProvisioningUpdates`, method
      app-store-connect. Record what Apple's tools accept.
- [x] `Tina4Store.swift`: compiles for macOS 12+ as well as iOS (no UIKit in
      it today; check the `Tina4Redraw` notification reaches the Cocoa shell).
- [x] Mac shell: a store build (`-dTINA4_STOREKIT`) installs the StoreKit
      adapter at startup instead of the local one. The desktop timer repaints
      when purchase news arrives (`Tina4PurchaseTakeRepaint`, set by every
      delivery), the Mac stand-in for iOS's `Tina4Redraw` notification.
- [x] CLI `release macos`: swiftc → static lib, FPC link with the Swift
      runtime + StoreKit, `.app` bundle (Info.plist, icon, sandbox
      entitlements), archive, export → `.pkg`. The bundle carries the page and
      everything it loads (`app.html`, `assets/`, the same set the iOS build
      stages) in `Contents/Resources`, where `main.pas` already looks.
- [x] `RunApp` (Tina4App, macOS): started from a `.app` whose template is
      not where the app pointed (Finder starts apps with cwd `/`, and the
      scaffold passes `GetCurrentDir`), switch to `Contents/Resources` so the
      template, `assets/` and icon paths resolve. Fixes every project, not
      only ones that hand-code the lookup like Knight's Tour.
- [x] Bundle resources: root `*.html`, `src/templates/`, `assets/`, `fonts/`,
      plus `tina4.json` `"macos": {"resources": [...]}` for anything else.
- [x] Spike: `Tina4Store.swift` compiles for macOS 12 unchanged
      (`swiftc -emit-library -static`), links into an FPC binary with
      `-L` to the SDK and toolchain Swift dirs, `-framework StoreKit`,
      `-rpath /usr/lib/swift`, and runs with the StoreKit adapter installed.
      FPC's `-WM12.0` breaks the link (`pointer not aligned in
      FPC_THREADVARTABLES`), so the binary keeps FPC's 11.0 target and
      Info.plist's `LSMinimumSystemVersion` 12.0 enforces the floor.
- [x] CLI `publish macos` (Knight's Tour build 4 uploaded with the Xcode
      account and processed to Ready to Submit, 2026-12-09): upload like `publish ios`.
- [x] Docs: README test commands + a Mac App Store section in
      docs/TOOLING-DISTRIBUTION.md.
- [x] `plan/purchases.md`: a macOS App Store column in the parity table.

### Knight's Tour (app side, after the PR merges)
- [ ] iPad app on Mac: run the iOS build as "Designed for iPad" on this Mac,
      check board, taps, unlock; then "Verify Compatibility" in App Store
      Connect. (Ships with the iOS 1.0 review; no code.)
- [ ] Native: add the macOS platform to the same App Store Connect record
      (one record = universal purchase, the $1.99 unlock is shared), Mac
      screenshots, `release macos`, `publish macos`, submit.
- Note: once the native macOS app is live, Apple stops offering the iPad
      version on Macs; the native app replaces it.

## Parity (store adapters)
| Platform | Purchases | Release | Upload |
|---|---|---|---|
| iOS | ✅ StoreKit 2 | ✅ `release ios` | ✅ `publish ios` |
| macOS (dev) | ✅ local file | n/a | n/a |
| macOS (App Store) | ❌ → StoreKit 2 | ❌ → `release macos` | ❌ → `publish macos` |
| Android Play / Amazon | ✅ | ✅ | ✅ Play |
| Windows | local file | signed exe | n/a (no store) |

Apple Silicon only: this FPC has no x86_64-darwin units, so the native app is
arm64 (Intel Macs cannot get it; the iPad-on-Mac route has the same limit).

## Tests (written first, real, no doubles)
- [x] StoreKit bridge on macOS (4/4; red with the retry removed): the 4 tests from `tests/ios/storekit` also
      run with a macOS host (SKTestSession works on macOS 12+);
      `tests/ios/test_storekit.sh macos`.
- [x] `tests/cli/test_macos_release.sh` (24 checks) (needs Xcode), building a small
      store-enabled fixture app:
      - the bundle exists with the Info.plist keys from tina4.json;
      - the bundle carries `Contents/Resources/app.html` and `assets/`, and
        the bundled binary started with cwd `/` (as Finder does) renders the
        page, not "app.html not found";
      - the binary links StoreKit (`otool -L`) and carries the StoreKit
        adapter, not the local one;
      - the entitlements include `com.apple.security.app-sandbox`;
      - `codesign --verify --deep --strict` passes; the `.pkg` is signed
        (`pkgutil --check-signature`);
      - negative: a project without `"store"` gets no StoreKit link;
        `build macos` still uses the local adapter.
- [x] `tests/test_bundle_paths.pas` (9/9; red against a no-op stub): real temp `.app` layouts. From cwd `/`
      with the template only in Resources → resolves to Resources; a dev run
      with the template in cwd → unchanged; no bundle → unchanged.
- [x] Every new test proven by mutation: no sandbox key, no StoreKit define,
      no assets copied, no bundle lookup in RunApp, no repaint flag: each red.
      Not covered: RunApp's change of working directory (survives mutation;
      it only matters for relative icon/file paths, not the page).
- [x] Full `tools/run-compliance.sh` green: unit 8/8, raster 11/0, reftests
      225/0; `tina4pascal test` all pass; Android billing 27/0; StoreKit iOS
      4/4 and macOS 4/4 (2026-12-09, macOS 27.2, Xcode 27.2, FPC 3.2.2).
- [ ] Manual, recorded here: the Knight's Tour Mac build launched sandboxed,
      unlock bought in the StoreKit sandbox.

## Non-goals
- Intel / universal binaries (needs an x86_64-darwin FPC).
- Direct download (Developer ID + notarisation) outside the Mac App Store.
- Mac Catalyst.

## Bugs
- [x] Spike bundle showed "app.html is not found" (found by the user,
      2026-12-09): the bundle had only the binary. Covered by the bundle test.
- [x] A no-products `release macos` after a store one failed to link: FPC
      kept units compiled with `-dTINA4_STOREKIT`. The build folder is now
      cleaned when the flags change (`.flags` stamp); test section 3 covers it.

## Commits
- d946b0b  Mac App Store release: release macos / publish macos with StoreKit 2

## Status: In progress (tina4pascal done; Knight's Tour Mac release pending)
