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
