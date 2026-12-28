# Tooling, portability & store distribution

How a Tina4Pascal project stays **zip-portable / git-committable and builds on
anyone's computer**, where the build tools and signing assets live, and what it
takes to ship to the **Play Store**, **App Store** and **TestFlight**.

Status legend: ✅ done · 🏗 build in progress · ⬜ planned.

## Two roots: machine cache vs. portable project

**1. Machine toolchain cache — `~/.tina4/` (downloaded once, shared by every
project, never committed).** Override the root with `TINA4_HOME`.

```
~/.tina4/
  toolchains/
    fpc/<ver>/            # FPC + cross RTLs
    android/sdk/          # cmdline-tools, build-tools/<v>, platforms/<v>, platform-tools
    android/ndk/<v>/
    bin/                  # pymobiledevice3, xcodegen, …
  keystores/              # RELEASE keystores = secrets, per bundleId, never in a repo
    com.tina4.myapp.jks
  toolchain.json          # resolved paths + installed versions on THIS machine ⬜
```

The CLI resolves every tool **env → `~/.tina4` → common system locations** ✅, so
this Mac (FPC at `~/fpc`, SDK under `/opt/homebrew`) keeps working while a clone
resolves tools wherever they are. `tina4pascal setup <fpc|android|ios>` installs
into `~/.tina4` at the versions the project pins 🏗.

**2. Project folder — portable, commit/zip it and it runs anywhere.**

```
myapp/
  tina4.json             # pins tool VERSIONS + signing CONFIG (not secrets)   ✅
  app.pas                # entry point — configurable via tina4.json "main"    ✅
  src/{routes,orm,services,templates}/                                          ✅
  assets/  migrations/                                                          ✅
  signing/
    debug.keystore       # committable shared debug key (installable debug only) ✅
    README.md            # how to point at a release key                         ✅
  platforms/             # generated, committable, regenerable host scaffolds    ⬜
    android/  ios/        #   (`tina4pascal sync` regenerates from tina4.json)
  build/                 # gitignored outputs                                    ✅
  .tina4/local.json      # gitignored per-machine overrides / release creds      ⬜
  .gitignore             # ignores build, *.keystore except signing/debug        ✅
```

### The portability contract
`git clone && tina4pascal setup && tina4pascal build <target>` works anywhere:
**the project pins tool versions, the CLI resolves/downloads the paths.** Debug
signing travels with the repo (deterministic debug builds); release signing lives
in `~/.tina4/keystores` or env and is only *referenced* by `tina4.json`.

## Entry point ✅
`tina4.json → "main"` selects the compiled `.pas` (default `app.pas` at the
project root). Desktop targets compile it to an executable; mobile targets build a
host package (below). `app.pas` and `tina4.json` carry inline comments explaining
what to change.

## The mobile UI: one render path everywhere ✅→🏗
`<host> --dump-html <file>` renders the project's Twig entry template to static
HTML ✅. The Android/iOS host bundles that as its asset, so a phone shows the exact
same UI the desktop renders — no second templating path.

## Android → APK / AAB / Play 🏗
`tina4pascal build android` packages a scaffolded project gradle-free (reusing the
reference app's Java + JNI + `aapt2/d8/apksigner`):
- **applicationId** = `bundleId` via `aapt2 link --rename-manifest-package <id>
  --custom-package com.tina4.pascal` (keeps the shared Java/R package, sets the
  store id); activity referenced by FQCN.  ✅ *(verified on the emulator: a
  scaffolded project installs as its own `com.tina4.<name>` and renders its UI)*
- **icons** from the project icon (`"icon"` in tina4.json, else
  `assets/icon.png`, else the Tina4Pascal mark), at every mipmap density, or a
  project's complete `android/res` launcher set as is.  ✅
- **min/target SDK** from `tina4.json`.  ✅
- **debug build** signs with `signing/debug.keystore` (falls back to the repo key). ✅
- **UI** = `--dump-html` of the entry template, bundled as the `showcase.html`
  asset.  ✅  · project `assets/` are bundled into the APK ✅ and a relative
  `<img src="assets/…">` resolves on-device ✅ — MainActivity extracts the APK
  assets to `filesDir/assets/` and the Android shell resolves relative image
  paths against that base (`nativeSetAssetBase`).
- **release**: `tina4pascal release android` → a **signed, validated AAB**
  (Play requires an `.aab`, not an `.apk`).  ✅ *(verified: AAB →
  `bundletool build-apks`/`install-apks` → installs + runs on the emulator)*
  - gradle-free via `bundletool` (auto-downloaded to `~/.tina4/bin`): `aapt2 link
    --proto-format` → AAB base-module layout → `build-bundle` → `jarsigner` with
    the upload key → `bundletool validate`.  ✅
  - version from `tina4.json.android.versionCode`/`versionName` (Play needs them). ✅
  - signs from `TINA4_KEYSTORE`/`TINA4_KEY_ALIAS`/`TINA4_KS_PASS`.  ✅
- **upload**: `tina4pascal publish android` via the Play Developer API — wired ✅
  (curl + openssl RS256 JWT → OAuth → edits.insert/upload/track/commit). Needs a
  Play **service-account JSON** (`TINA4_PLAY_JSON`, in `~/.tina4/`, never
  committed); optional `TINA4_PLAY_TRACK` (default `internal`).  ⬜ *(runs with
  your Play account)*

## iOS → .app / IPA / TestFlight / App Store 🏗
Per-project host staged from the reference app (`ios/`): the FPC engine `.a` +
the shared Cocoa/iOS shell, `xcodegen`-generated project with the project's bundle
id / version, bundling `--dump-html` as the UI.
- `tina4pascal build ios` → **compiles + links + bundles** the device app unsigned
  (`CODE_SIGNING_ALLOWED=NO`; the FPC engine is device-arm64, no simulator slice).
  ✅ *(verified: a scaffolded project builds a `com.tina4.<name>` .app)*
- **assets** — the project's `assets/` folder is bundled into the app and a
  relative `<img src="assets/…">` resolves against the bundle `resourcePath`
  (`tina4_set_asset_base`, the iOS analogue of Android's asset base).  ✅
  *(verified: the built .app contains `assets/icon.png`)*
- **iPhone / iPad** — `tina4.json` `"ios": {"devices": "universal"}` builds for
  iPhone + iPad (TARGETED_DEVICE_FAMILY `1,2`, and the four iPad orientations
  App Store validation requires); the default `"iphone"` builds iPhone-only.
  Use `@media (orientation: landscape)` / `min-width` to lay out the iPad.  ✅
- **Export compliance** — `tina4.json` `"usesNonExemptEncryption": false`
  (or `true`) is your own answer to App Store Connect's encryption question.
  `build ios` / `release ios` write it into the app's Info.plist as
  `ITSAppUsesNonExemptEncryption`, so uploads stop showing "Missing
  Compliance". Leave it out and the key is left out: App Store Connect asks
  for each build. `false` fits an app whose only encryption is Apple's own
  (HTTPS through the OS); `true` means you also need Apple's export
  documentation. The CLI never guesses; any other value stops the build.
  See ADR-0020.  ✅
- **Background modes** — none by default. App Review rejects a mode the app
  does not visibly use (Guideline 2.5.4: Knight's Tour build 6 was rejected
  for the old template's `audio` and `location`). List what you need:
  `"ios": {"backgroundModes": ["audio", "location"]}`.
  - `location`: needed by `Tina4LocationStartBackground`. Without it the
    call answers `unavailable` and tells the page which setting to add
    (iOS would otherwise stop the app with an exception).
  - `audio`: keeps microphone/camera capture running while the app is in
    the background or the screen is locked. Without it, capture stops when
    the app leaves the screen.
  - Anything else stops the build. Add a mode only for a feature App Review
    can see working, and say how to see it in the review notes. ADR-0021.  ✅
- `tina4pascal release ios` → `xcodebuild archive` → `-exportArchive`
  (app-store-connect, `-allowProvisioningUpdates` so Xcode creates the
  distribution cert + profile on first run) → signed **IPA**. Needs an Apple
  **Team ID** (`TINA4_IOS_TEAM` / `tina4.json ios.team`) and an Apple ID signed
  in to Xcode.  ✅ *(verified: Knight's Tour 1.0.0)*
- `tina4pascal publish ios` → uploads to App Store Connect. With
  `TINA4_ASC_KEY_ID` + `TINA4_ASC_ISSUER` (+ the `.p8` in
  `~/.appstoreconnect/private_keys/`) it uses `xcrun altool` (CI); without
  them it uploads the archive with the Xcode account. The app record must
  exist in App Store Connect first, and every upload needs a new
  `versionCode` (build number). TestFlight = upload + add testers; App Store
  = submit for review.  ✅

### Mac App Store (`release macos` / `publish macos`)
- `tina4pascal release macos` → `build/macos-store/<title>.app` and
  `build/macos-store/<name>.pkg`:
  - **Purchases**: when `tina4.json` sells products, `ios/app/Tina4Store.swift`
    is compiled for macOS 12 (`swiftc -emit-library -static`) and linked into
    the FPC binary with `-dTINA4_STOREKIT`, so `RunApp` sells through
    StoreKit 2, never the local ledger that `build macos` uses for development.
    An app that sells nothing links no StoreKit.
  - **Bundle**: the project's root `*.html`, `src/templates/`, `assets/` and
    `fonts/` go to `Contents/Resources`, plus anything listed in
    `"macos": {"resources": [...]}`. `RunApp` finds them there when Finder
    starts the app with the working directory `/` (`Tina4BundlePaths`).
  - **Info.plist** from `tina4.json`: `bundleId`, `title`, `versionName`,
    `versionCode` (build number), the icon (see "App icons" below), and `"macos": {"category": "public.app-category.…"}` (required).
    Minimum macOS 12.0 (StoreKit 2). `ITSAppUsesNonExemptEncryption` comes
    from `"usesNonExemptEncryption"` exactly as on iOS (left out when unset).
  - **App Sandbox** is always on; add keys with
    `"macos": {"entitlements": ["com.apple.security.network.client"]}`.
  - **Signing**: the bundle goes into an `.xcarchive` that
    `xcodebuild -exportArchive -allowProvisioningUpdates` signs with the team's
    automatic signing (Apple Distribution, Mac Installer, Mac App Store
    profile). No certificates to create by hand. Needs the Apple Team ID
    (`ios.team` / `TINA4_IOS_TEAM`) and an Apple ID signed in to Xcode.
  - `TINA4_MACOS_SIGN=adhoc` stops after an ad-hoc-signed bundle (no Apple
    account; used by `tests/cli/test_macos_release.sh`).
  - Apple Silicon (arm64) only: FPC here has no x86_64-darwin target.
- `tina4pascal publish macos` → uploads like `publish ios` (API key with
  `altool --type macos`, or the Xcode account). Add the **macOS platform** to
  the app's App Store Connect record first; one record with both platforms
  shares its in-app purchases (universal purchase).

## Screen recordings for review (`record`)
App Review may ask for a screen recording from a physical device.

```sh
tina4pascal record ios review.mp4               # until Ctrl+C or: tina4pascal record stop
tina4pascal record android review.mp4 --duration 60
```

- **iOS** needs the phone on a USB cable, unlocked and trusted. Devices that
  offer CoreDevice screen recording use it; others go through
  `Tina4Record.app` (built by `setup ios`), which macOS asks Camera access
  for once: a USB device's screen counts as a camera.
- **Android** uses the device's `screenrecord` (180 s per recording).
- A still screen keeps its full length in the video; sound is not recorded.
- See ADR-0019.

## tina4.json: every setting that changes a store build

One place for the switches. Each row is read by the CLI at build time and
written into the built app; nothing here is guessed. "Where" is the key's
place in `tina4.json`.

| Where | Values (default) | Platforms | What it does |
|---|---|---|---|
| `name` | text (folder name) | all | Binary and archive name; the default bundle id comes from it. |
| `title` | text (`name`) | all | The name under the icon: `CFBundleDisplayName` / app label, Mac `.app` name. |
| `bundleId` | reverse DNS (`com.tina4.<name>`) | all | Bundle id / application id. Must match the App Store Connect / Play record. |
| `main` | file (`main.pas`) | all | The program that calls `RunApp`. |
| `appUnits` | list of unit names (none) | all | Units compiled into the phone engine; their actions exist on device. |
| `versionName` | text (`1.0`) | all | Marketing version: `CFBundleShortVersionString` / `versionName`. |
| `versionCode` | number (`1`) | all | Build number: `CFBundleVersion` / `versionCode`. Every upload needs a new one. Top level or inside `"android"`. |
| `icon` | png path (`assets/icon.png`, else the Tina4 icon) | iOS, Android | App icon source. |
| `macIcon` | `.icns` or png (`assets/icon.icns`, else `icon`) | macOS | Mac app icon. |
| `usesNonExemptEncryption` | `true` / `false` (not set) | iOS, macOS | `ITSAppUsesNonExemptEncryption`. Your legal export answer; not set means App Store Connect asks for every build. ADR-0020. |
| `ios.team` | Apple Team ID (not set; `TINA4_IOS_TEAM` wins) | iOS, macOS | Signing team for `deploy`/`release`/`publish`. |
| `ios.devices` | `iphone` / `universal` (`iphone`) | iOS | `universal` adds iPad (family `1,2`) and the four iPad orientations. |
| `ios.backgroundModes` | list of `audio`, `location` (none) | iOS | `UIBackgroundModes`. Only what a visible feature uses (Guideline 2.5.4). ADR-0021. |
| `macos.category` | `public.app-category.…` (none: `release macos` stops) | macOS | `LSApplicationCategoryType`; the Mac App Store requires it. |
| `macos.resources` | list of paths (none) | macOS | Extra files copied into `Contents/Resources`. |
| `macos.entitlements` | list of entitlement keys (sandbox only) | macOS | Added to the App Sandbox entitlements. |
| `store.products` | list of `{id, type, title, price}` (none) | all | In-app purchases. None: no StoreKit / billing code is linked. ADR-0017. |
| `store.screenshots` | list of `{name, script}` (none) | tooling | Scenes for `store screenshots`; not part of the app. |
| `androidStore` | `play` / `amazon` (`play`; `TINA4_ANDROID_STORE` wins) | Android | Which store SDK a selling app links. ADR-0018. |
| `amazonKey` | pem path (`android/AppstoreAuthenticationKey.pem`) | Android (amazon) | Amazon Appstore authentication key. |
| `androidMinSdk` / `androidTargetSdk` | numbers (`21` / `34`) | Android | `minSdkVersion` / `targetSdkVersion`; a store SDK may raise the minimum. Google Play needs a target of 36 or higher (from 31 Aug 2026), and `release check android` fails below it. |

Always in an iOS app (not switches): the camera, microphone and location
permission texts. The runtime links those APIs into every app, and App Store
Connect rejects an upload whose binary uses them without the text.

## App Review: what has been rejected, and how to avoid it

| When | Guideline | Cause | Avoid it |
|---|---|---|---|
| Knight's Tour 1.0.0, 9 Dec 2026 | 2.1 Information needed | Apple asked for a physical-device recording, starting from the app launch, plus answers about the purchase. | Record with `tina4pascal record ios` from the Home Screen; answer every numbered question in the reply and in the review notes. |
| Knight's Tour 1.0.0 (6), 10 Dec 2026 | 2.5.4 Software requirements | The template declared background `audio` and `location` for every app. | Declare only `ios.backgroundModes` a reviewer can see in use (ADR-0021). |
| Every upload until 10 Dec 2026 | Export compliance | No `ITSAppUsesNonExemptEncryption` key: "Missing Compliance". | Set `usesNonExemptEncryption` (ADR-0020). |

## Release check (`release check`)

`release` checks what it built, and `publish` checks again before uploading
anything (ADR-0022). Run it on its own with:

```sh
tina4pascal release check ios        # build/ios/<name>.ipa
tina4pascal release check macos      # build/macos-store/<name>.pkg
tina4pascal release check android    # build/android/<name>.aab
tina4pascal release check ios some/other.ipa
```

It reads the **built file**, not the source, and prints one line per check:
✓ passed, ✗ failed (with the fix), ! a warning. Any ✗ makes it exit 1, and
then `publish` uploads nothing. There is no flag to skip it: fix `tina4.json`
or rebuild.

| Check | iOS | macOS | Android |
|---|---|---|---|
| Version and build number equal `versionName` / `versionCode` | ✓ | ✓ | ✓ |
| `ITSAppUsesNonExemptEncryption` equals `usesNonExemptEncryption` (! when neither is set) | ✓ | ✓ | |
| `UIBackgroundModes` equals `ios.backgroundModes` | ✓ | | |
| Every permission text the runtime needs is present and not empty | ✓ | ✓ | |
| The app icon matches the project's icon source | ✓ | ✓ | |
| Signed for the store: Apple Distribution (Mac: also the Mac Installer package signature), signature intact, team, no `get-task-allow` | ✓ | ✓ | |
| App Sandbox on | | ✓ | |
| `targetSdkVersion` at least Google Play's minimum (36, from 31 Aug 2026) | | | ✓ |
| Signed with the upload key, not the debug key, and the signature verifies | | | ✓ |
| Permission list printed, so a surprise permission is seen | | | ✓ |

The store rules (Play's minimum target SDK, the icon tolerance) are written
once at the top of the release-check section of `tools/tina4pascal`.

## Store screenshots (`store screenshots`)

List the scenes once in `tina4.json`. Each scene is a list of `--script`
commands (`click X Y`, `drag`, `key text`, `scroll`, `dispatch action args`…):

```json
"store": {
  "screenshots": [
    { "name": "01-home", "script": [] },
    { "name": "02-play", "script": ["click 120 300", "dispatch game.solve"] }
  ]
}
```

```sh
tina4pascal store screenshots all              # every store size, every scene
tina4pascal store screenshots iphone 02-play   # one size, one scene
```

The headless macOS build renders each scene at the store's viewport and pixel
density, into `store/screenshots/<target>/<name>.png`:

| Target | CSS viewport | Pixels | Store slot |
|---|---|---|---|
| `iphone` | 440×956 @3x | 1320×2868 | App Store iPhone 6.9" |
| `ipad` | 1032×1376 @2x | 2064×2752 | App Store iPad 13" |
| `mac` | 1440×900 @2x | 2880×1800 | Mac App Store |
| `android` | 360×720 @3x | 1080×2160 | Google Play phone |

Every file is checked for its exact size. Captions and device frames are the
app's own; `TINA4_SNAP_SCALE` (1 to 4) sets the pixel density of any headless
`snap`.

## Store access (`doctor`)

`tina4pascal doctor` ends with a **Store access** section:
- **Apple**: with `TINA4_ASC_KEY_ID`, `TINA4_ASC_ISSUER` and the `.p8` key, it
  makes one App Store Connect request and reports whether the key works.
  Without a key it says whether an account is listed in Xcode. A listed
  account can still have lost its sign-in; that shows only when `release`
  exports, and the release then names the fix (Xcode → Settings → Accounts).
- **Android**: the upload key (`TINA4_KEYSTORE`, `TINA4_KEY_ALIAS`,
  `TINA4_KS_PASS`) is opened with `keytool`; the Play service-account file
  (`TINA4_PLAY_JSON`) is read for its email and key.
- It also reports an Xcode whose first-launch setup has not run (after an
  update), which makes `simctl` and `devicectl` hang.

## Testing purchases

A one-off (non-consumable) product can be bought once per account. To test
buying it again:

- **Desktop and headless runs** keep purchases in memory (headless) or in the
  app's local store file; a fresh headless run starts with nothing bought.
- **iOS Simulator, or a device run from Xcode**: `tina4pascal storekit` writes
  `Products.storekit` from `tina4.json`, and the Run scheme uses it. In Xcode,
  Debug → StoreKit → Manage Transactions, delete the transaction, then buy
  again.
- **iOS and Mac with App Store Connect (sandbox)**:
  1. App Store Connect → Users and Access → Sandbox → add a tester (an email
     address that is not a real Apple Account).
  2. On the iPhone: Settings → Developer → Sandbox Apple Account, sign in with
     the tester. On the Mac, sign in when the purchase sheet asks.
  3. To buy again: App Store Connect → Users and Access → Sandbox → the
     tester → Clear Purchase History. The next launch sees nothing owned.
  The app cannot do this itself: StoreKit has no call that gives a
  non-consumable back.
- **Google Play**: Play Console → Settings → License testing, add the tester's
  Google account, and install from an internal-testing track. Test cards are
  never charged. To buy again, refund and revoke the order in Play Console →
  Order management.
- **Amazon**: install Amazon App Tester with an `amazon.sdktester.json`
  listing the products; its menu clears purchases.

## What a user must supply for the stores (checklist)
- **Play**: a Google Play Developer account; a **release keystore** (`tina4pascal
  keygen`, kept in `~/.tina4/keystores`); a Play **service-account JSON** for
  automated upload; store listing (icon, screenshots, privacy policy).
- **App Store / TestFlight**: an Apple Developer Program membership; **Team ID**;
  an **App Store Connect API key** (`.p8` + issuer id + key id); an app record +
  bundle id registered in App Store Connect; a distribution cert + provisioning
  profile (the CLI can create these via the API).

## Secrets rule (applies everywhere)
Committable: `tina4.json`, `app.pas`, `src/`, `assets/`, `signing/debug.keystore`,
generated `platforms/`. **Never committed**: release keystores, `.p8`/service-account
keys, store passwords — they live in `~/.tina4/` or env and are only referenced by
config. `.gitignore` enforces this (`*.keystore`/`*.jks` ignored except the debug key).
