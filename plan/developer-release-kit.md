# Developer release kit

## Status: Built (2026-12-17); PR open, two items deferred (below)

Decision: ADR-0022.

## Outcome
A developer gets from "the app works" to "the app is in review" with the CLI
alone. Each problem that cost Knight's Tour an upload, a review round or a
day of hand work is caught or done by a command before anything reaches
Apple or Google.

## What went wrong on Knight's Tour

| What happened | Cost | Covered by |
|---|---|---|
| Missing Compliance on every iOS upload | manual questions per build | done: ADR-0020 |
| App Review wanted a screen recording (2.1) | a review round | done: `record ios/android` |
| Template background modes (2.5.4) | a review round | done: ADR-0021 |
| Nobody looked at the built Info.plist before upload | both rejections above | **1. `release check`** |
| `release ios` said "export failed" with no reason (Xcode signed out) | an hour of digging | **2. export errors** |
| Xcode sign-in expired; found only when the upload failed | two sign-in rounds | **3. `doctor` store access** |
| Store screenshots made by app-specific Python scripts | about a day | **4. `store screenshots`** |
| Buying `unlock_all` again for each test needed a new sandbox account | slow purchase testing | **5. purchase testing** |

## Changes, in build order

### 1. `tina4pascal release check <ios|macos|android>`
Reads the **built artifact** (the IPA, the .pkg, or the AAB), not the
source, and prints one line per check, ✓ or ✗ with the fix.

iOS and macOS:
- [x] Version and build number equal tina4.json `versionName` / `versionCode`.
- [x] `ITSAppUsesNonExemptEncryption` present (warns, not fails, when
      tina4.json leaves it unset).
- [x] `UIBackgroundModes` equals tina4.json `ios.backgroundModes` exactly
      (none when unset).
- [x] Every `NS…UsageDescription` the binary needs is present and not empty.
- [x] The app icon in the bundle matches the project's icon source (the
      same comparison as `tests/cli` icon tests).
- [x] Signed for distribution: `codesign --verify`, Apple Distribution
      identity, `get-task-allow` false, team equals `ios.team`.
- [x] macOS: App Sandbox entitlement on, the .pkg is signed with the Mac
      Installer identity.

Android (AAB):
- [x] `versionCode` / `versionName` equal tina4.json.
- [x] `targetSdkVersion` meets Google Play's current minimum (the number
      lives in one place in the CLI).
- [x] Signed with the upload key (`jarsigner -verify`), not the debug key.
- [x] Permission list printed, so a surprise permission is seen.

Wiring:
- [x] `release ios|macos|android` runs the check after building.
- [x] `publish ios|macos|android` runs it first and stops on any ✗. There
      is no override flag; the fix is in tina4.json or the build (ADR-0022).

### 2. `release ios` says why the export failed
- [x] Print Xcode's own error lines, as `publish ios` already does, plus the
      likely cause ("No Accounts": sign in under Xcode → Settings → Accounts).

### 3. `doctor` checks store access
- [x] iOS/macOS: an Apple ID is listed in Xcode's accounts, or
      `TINA4_ASC_KEY_ID` + `TINA4_ASC_ISSUER` with a readable key file. With
      the API key, `doctor` makes one real App Store Connect request to prove
      the key works.
- [ ] Names the iOS device that `deploy ios` and `record ios` will use.
      **Deferred:** not built; `doctor` already lists booted simulators, and naming the cable device needs `devicectl`, which is slow. Next pass.
- [x] Android: `TINA4_KEYSTORE` is readable and the alias exists;
      `TINA4_PLAY_JSON` is readable.
- [x] Limit, stated in the output: an expired Xcode sign-in cannot be seen
      without a real export. With an Xcode account and no API key, `doctor`
      reports "account listed, not proven".

### 4. `tina4pascal store screenshots <iphone|ipad|mac|android> [scene …]`
- [x] Drives the headless macOS build at each store's viewport, the way
      knights-move's `capture.py` does, and writes exact-size PNGs:

      | Target | Size | Viewport (points) |
      |---|---|---|
      | iphone (6.9") | 1320×2868 | 440×956 @3x |
      | ipad (13") | 2064×2752 | 1032×1376 @2x |
      | mac | 2880×1800 | 1440×900 @2x |
      | android (phone) | 1080×2160 | 360×720 @3x |

- [x] Scenes come from tina4.json `"store": {"screenshots": [{"name",
      "script"}]}`; the script uses the htmlviewer's existing `--script`
      commands (click, drag, key, wheel).
- [x] Captions and device frames stay with the app; the CLI makes the raw
      screens at the right sizes.
- [ ] Knight's Tour moves its `capture.py` scenes into tina4.json, and its
      `frames.py` reads the new output folder.
      **Deferred:** belongs to the knights-move repo; done there after this merges.

### 5. Purchase testing
- [x] Docs (`docs/TOOLING-DISTRIBUTION.md`, purchases section):
      - iOS/macOS sandbox tester: create one, sign in under Settings → App
        Store → Sandbox Account, and use "Clear Purchase History" in App
        Store Connect to buy a non-consumable again.
      - Local StoreKit file (`tina4pascal storekit`): delete transactions in
        Xcode's Transaction Manager.
      - Google Play licence testers, and Amazon App Tester.
- [ ] Android, **debug builds only**: `Tina4PurchasesForget(productId)`
      consumes the purchase so it can be bought again. Release builds do not
      contain it: it is compiled out, and `release check android` fails if
      the symbol is present.
      **Deferred:** cannot be proven without a Play Console test product and a licence tester signed in on the emulator. The docs cover Play's refund/revoke route meanwhile.
- [x] iOS: no in-app "forget". StoreKit cannot undo a non-consumable, and a
      local-only reset would lie to the page about what Apple holds.

## Cut from this plan: iOS live input through WebDriverAgent
It was on the first list. It would let `tap`/`swipe`/`text ios` drive a real
iPhone. Store screenshots no longer need it (item 4 uses the headless Mac
build), and App Review recordings are done by hand on the device. It needs
an Xcode project, a signed runner, and the tunnel on every run, which is
weeks of work for a debugging convenience. It gets its own plan if wanted.

## Tests (real builds and real tools, no mocks, zero skips)
- [x] `tests/cli/test_release_check.sh`: real `build ios` / `release macos`
      / `release android` of fixtures, then one fixture per defect (wrong
      build number, stray background mode, empty purpose string, icon that
      differs from the source, debug-signed AAB, low targetSdk, forget symbol
      in a release build), each giving its own ✗ line and a non-zero exit;
      the clean fixture passes.
- [x] `publish` refuses a failing artifact before any network call.
- [x] `tests/cli/test_doctor_store.sh`: missing key file, wrong alias and
      unreadable Play JSON each named. The live App Store Connect request
      runs against the real account (needs the API key on this Mac).
- [x] `tests/cli/test_store_screenshots.sh`: each target's PNG has the exact
      size; a scene's script really runs (typed scene differs from plain);
      the 3x picture is the rendered page, not an empty bitmap.
- [ ] Android forget: on the emulator with a Play test product, buy →
      forget → buy again succeeds; the release AAB lacks the symbol.
      **Deferred:** see the deferred Android forget above.
- [x] Mutation: remove each check in turn and its defect fixture goes green
      (it must go red).

## Open questions for the developer
1. Is an App Store Connect API key wanted? Without one, `doctor` cannot
   prove access and `publish` keeps using the Xcode account.
2. Should the Android Play screenshots also cover the 7" and 10" tablet
   sizes, or only phones?

## Results (2026-12-17, at HEAD, this Mac)
Full suites, zero failures and zero skips: unit all pass, compliance 225/0,
raster 11/0, icons 33/0, macos release 33/0, ios build 12/0, StoreKit iOS 7/0
and macOS 7/0, android billing 46/0, doctor store 17/0, store screenshots 17/0,
release check 48/0.

Mutation: 14/14 release-check mutants killed (build number iOS/macOS/Android,
background modes, encryption, purpose strings, icon tolerance, unsigned app,
broken seal, bare .app, Play target SDK, debug key, unsigned AAB, publish
gate); doctor keystore alias and ASC 401 mutants killed; removing
`TINA4_SNAP_SCALE` from `store screenshots` fails 6 size checks; the
compile-error and Xcode-error-lines fixes each fail their test when reverted.

Real use: Knight's Tour 1.0.1 (8) built with this CLI; `release check` passed
for iOS and macOS, and both builds uploaded.

Open questions: answered by default (no ASC key: "listed, not proven";
phones only for Play).

## Commits
