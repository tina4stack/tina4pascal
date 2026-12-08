# ADR-0018: Pinned Maven closures for store SDKs, linked only into apps that sell

- **Status:** Accepted
- **Date:** 2026-12-08
- **Extends:** ADR-0006 (Gradle-free Android build), ADR-0017 (purchase adapters)

## Context

Google Play Billing 8 (required for new apps and updates from 31 August 2026)
is published only as a Maven AAR with a transitive closure: 44 artifacts for
8.3.0, mostly androidx and Play services, several with resources and
manifest entries. The Android build has no Gradle (ADR-0006), so it has no
dependency resolver, AAR support, R-class generation for libraries or manifest
merger. The Amazon Appstore SDK is a Maven jar
that needs manifest entries and a per-app key file. Most apps built on the
engine sell nothing and must not pay for any
of this in APK size, method count or permissions.

## Decision

- **Resolve once, offline, by a maintainer.** `tools/maven-lock.py` walks the
  POMs (Google Maven, then Maven Central; highest version wins; test, provided
  and optional scopes skipped) and writes a lock: one
  `group:artifact:version:packaging:sha256` line per artifact. Each store has
  a folder `android/stores/<store>/` with `deps.lock`, `java/` (its bridge) and
  an optional `AndroidManifest.xml` fragment. Play's lock is Billing 8.3.0
  (44 artifacts); Amazon's is the Appstore SDK 3.0.9 (one jar, no
  dependencies). Upgrading an SDK means re-running the tool and reviewing the
  diff.
- **Fetch and verify at build time, never resolve.** The CLI downloads each
  locked file once into `~/.tina4/maven` and checks its SHA-256. A mismatch
  deletes the file and stops the build; a tampered cache file is fetched
  again. `tina4pascal maven-fetch <lock>` does this on its own, for offline
  preparation.
- **AARs without Gradle.** Each AAR is unpacked under `build/android/out/deps`.
  `classes.jar` and `libs/*.jar` join the javac classpath and the d8 inputs.
  `res/` is compiled with aapt2 and linked as an overlay
  (`-R`, `--auto-add-overlay`). The link writes an R class for every library
  package (`--extra-packages`, `--java`), so javac and d8 now run after the
  link (the dex is zipped in afterwards, so the order is free). The AAB path
  does the same with the proto link.
- **Manifest merge.** `tools/manifest-merge.py` merges each library's
  permissions, `<queries>` and `<application>` children into the host
  manifest: `${applicationId}` substituted, `tools:` attributes dropped,
  `tools:node="remove"` skipped, duplicates keyed by tag and `android:name`
  (children merged), the app's own `<application>` attributes winning. It
  reports the highest library `minSdkVersion`; the build raises its own
  minSdk to that floor, with a warning (Billing 8 needs 23).
- **One store per build.** The store is chosen at build time: `build|deploy|
  release amazon`, `TINA4_ANDROID_STORE`, or `"androidStore"` in tina4.json;
  default play. An unknown name stops the build before compiling. Both
  bridges are `com.tina4.pascal.Tina4Billing` with the same static methods
  and natives, so one native adapter serves both, and the build compiles only
  the chosen store's. The Amazon APK is `<name>-amazon.apk`, beside the Play
  one. Amazon's SDK is a plain jar with no manifest, so its receiver and
  `<queries>` come from the store's manifest fragment, merged like a
  library's; its public key (`AppstoreAuthenticationKey.pem`, tina4.json
  `"amazonKey"`, default `android/AppstoreAuthenticationKey.pem`) is copied
  into the APK's assets, with a warning when missing.
- **Pay for what you use.** One gate, `android_sells` (tina4.json has
  `store.products`), controls all of it: the store's Maven closure, the
  manifest merge, the Java bridge (outside the always-compiled host
  sources), and the native adapter `Tina4PurchasesAndroid`, which is
  spliced into `libtina4.so` through `app_units.inc` with its JNI natives
  exported through a new `app_exports.inc` (FPC exports only from the library
  file). An app that sells nothing builds exactly as before: no Billing,
  androidx or Play services classes, no extra manifest entries, minSdk
  unchanged, no billing symbols in the native library.

## Consequences

- A Play APK grows by about 1.3 MB (dex 3.3 MB uncompressed) because there
  is no R8 shrinking in the Gradle-free build; an Amazon APK by about 0.16 MB.
  Neither carries the other store's code. Shrinking is a possible later
  step; it is not needed for correctness.
- Builds stay reproducible and offline after the first fetch; the network is
  only used for files not in the cache.
- The Windows CLI (`tools/tina4pascal.ps1`) does not implement the gate yet:
  its Android builds compile (the empty `app_exports.inc` is in the host) but
  do not sell on either store. Parity gap, tracked in `plan/purchases.md`.
- The merger is a small subset of the AGP merger. A future SDK that needs
  more rules (placeholders other than `${applicationId}`, `tools:replace` on
  conflicting values) extends `manifest-merge.py` and its tests first.
- Adding another Maven SDK is a new lock file plus a gate; the fetch, unpack
  and merge steps are shared.
