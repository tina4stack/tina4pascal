# Purchases (in-app purchase)

**Outcome:** a tina4pascal app can sell a one-off "unlock" (a non-consumable
product), restore it, and know at launch whether the user owns it, on the
App Store (iOS and iPadOS), Google Play and the Amazon Appstore (Fire tablets).
The typical use is a free download with one "unlock everything" purchase.
Design decision: [ADR-0017](adr/0017-in-app-purchases-store-adapters.md).

## Design

Same shape as `Tina4ShareItems` and `Tina4Location`: a shared Pascal unit with
no platform types, plus one small adapter per store.

```pascal
// shared contract — src/Tina4Purchases.pas
Tina4SetPurchaseCallback(@PurchaseChanged);        // async results
Tina4PurchasesStart(['unlock_all']);              // connect, load products, check owned
Tina4PurchaseProduct('unlock_all');               // show the store's buy sheet
Tina4RestorePurchases;                            // Apple requires a Restore button
Tina4Owns('unlock_all'): Boolean;                 // cached entitlement, works offline
Tina4ProductPrice('unlock_all'): string;          // localised price from the store
```

- **Entitlement cache:** the last answer from the store is saved in the app's
  data folder, so the app opens unlocked with no network. Every launch asks the
  store again and updates the cache. A refund or revoke shows up as not owned.
- **Callback statuses:** reuse `TTina4CapabilityStatus` (success, cancelled,
  pending, unavailable, failed) plus the product id. "Pending" covers Ask to Buy
  and slow card payments. Events: products, purchase, restore, revoke, and
  owned (the store's owned list was synced, which is how a refund made while
  the app was closed arrives).
- **Store choice:** at build time, not run time. `tina4.json` gets
  `"store": { "products": [{"id": "unlock_all", ...}] }`. The Android target
  picks Play or Amazon with `"androidStore": "play"|"amazon"` in tina4.json (or
  `TINA4_ANDROID_STORE`). The default is play.
- **No server:** purchase checks use each store's on-device verification
  (StoreKit 2 signed transactions, Play's purchase state, Amazon's receipt). A
  receipt server is out of scope.
- **Desktop and headless:** an adapter that keeps purchases in a local file, so
  the macOS build and the test runner can exercise the whole app flow (buy,
  restore, revoke) without a store. It is a real adapter, not a test double:
  it is what `build macos` ships with.

### iOS: StoreKit 2

- StoreKit 2 is Swift-only, and the iOS host is Objective-C. Add one Swift file,
  `ios/app/Tina4Store.swift`, that exports C functions with `@_cdecl`. Pascal
  calls these the same way it calls `tina4_ios_share_items`.
- Uses `Product.products(for:)`, `product.purchase()`,
  `Transaction.currentEntitlements`, `Transaction.updates` (purchases that
  finish later, refunds) and `AppStore.sync()` (Restore).
- Original StoreKit (`SKPaymentQueue`) is deprecated, so it is not used.
- `project.yml` gets the StoreKit capability. A `.storekit` configuration file
  lets the simulator test purchases without App Store Connect.

### Android: Google Play Billing Library 8

- Google requires Billing Library 8 or later for new apps and updates from
  31 August 2026, so the plan uses 8.
- Billing 8.3.0 ships as an AAR with 44 transitive artifacts (androidx,
  Play services base/basement/location/tasks, datatransport, firebase
  encoders). The CLI builds Android without Gradle, so it gets a small, pinned
  dependency step (ADR-0018):
  - a fixed list of Maven artifacts with SHA-256 checksums, downloaded once to
    `~/.tina4/maven` (the same way zxing and bundletool are fetched now);
  - each AAR's `classes.jar` goes to d8, and its `res/` goes to aapt2 with
    `--extra-packages`;
  - the manifest entries billing needs are merged in: the
    `com.android.vending.BILLING` permission, `ProxyBillingActivity`, and the
    `com.google.android.play.billingclient.version` meta-data.
  - Only included when `tina4.json` lists products and the store is Play: the
    closure, the Java bridge and the native adapter unit are all behind one
    gate, so other apps carry none of it (checked by test).
  - Billing 8 needs minSdk 23; a selling build raises minSdk to 23 with a
    warning. Apps that sell nothing keep their own minSdk.
- Java side: `Tina4Billing.java` (BillingClient, queryProductDetails,
  launchBillingFlow, acknowledgePurchase within 3 days, queryPurchases at start).
  It is called over JNI like `Tina4Share`.

### Android: Amazon Appstore (Fire tablets only)

- Amazon closed its Appstore on ordinary Android phones on 20 August 2025. It
  still runs on Fire tablets and Fire TV, so this target is Fire tablets only.
- Uses the Amazon Appstore SDK (IAP v3), `PurchasingService`. It is one AAR
  with no Google dependencies.
- `build android --store amazon` makes a separate APK for the Amazon developer
  console. The Play build never contains Amazon code, and the Amazon build never
  contains Play code.
- Testing uses Amazon's App Tester app on a Fire tablet (or the emulator) with
  a JSON product file.
- **Recommendation:** do this after Apple and Play are live. The adapter is
  small, but it needs a Fire device or emulator and its own store listing.

## Scope
- [x] `Tina4Purchases.pas` shared contract, entitlement cache, status mapping
- [x] Local-file adapter (desktop: ledger file; headless: in-memory ledger),
      installed by `Tina4App` when no store adapter is present. App tests drive
      it through their own actions; no `--script` commands were needed.
- [x] iOS adapter: `ios/app/Tina4Store.swift` (StoreKit 2) + `Tina4PurchasesIOS.pas`
- [x] iOS: StoreKit.framework in `project.yml`; `tina4pascal storekit` writes a
      StoreKit test file from `tina4.json` and `release`/`build ios` staging puts
      it on the Run scheme
- [x] Sim host (`ios/sim`) links the same Swift file and adapter (builds and links;
      a StoreKit purchase run from Xcode is still to do, see Tests)
- [x] CLI: pinned Maven fetch with checksums for Billing 8 and its closure
      (`tools/maven-lock.py`, `android/deps/billing.lock`, `maven-fetch`)
- [x] CLI: AAR handling (classes.jar to d8, res to aapt2 with library R
      classes, `tools/manifest-merge.py`), APK and AAB paths
- [x] Android Play adapter: `android/billing/java/.../Tina4Billing.java` +
      `Tina4PurchasesAndroid.pas`, spliced in only when the app sells
- [ ] Windows CLI (`tina4pascal.ps1`) parity for the Play gate
- [ ] Android Amazon adapter: `Tina4AmazonIAP.java`, `--store amazon` build flag
- [ ] Docs: `plan/purchases.md` becomes the feature doc; TOOLING-DISTRIBUTION gets store setup
- [ ] Example in `examples/` with one product

## Parity (platforms)
| Feature | macOS / headless | iOS | Android Play | Android Amazon |
|---------|------------------|-----|--------------|----------------|
| load products + price | ✅ (id only, no price) | 🟡 built, not run | 🟡 built, not run | ❌ |
| buy | ✅ | 🟡 built, not run | 🟡 built, not run | ❌ |
| restore | ✅ | 🟡 built, not run | 🟡 built, not run | ❌ |
| owned at launch, offline | ✅ | 🟡 built, not run | 🟡 built, not run | ❌ |
| refund / revoke seen | ✅ | 🟡 built, not run | 🟡 owned-list sync, not run | ❌ |

Built from macOS only; the Windows CLI does not apply the Play gate yet.

## Tests (written first, real — no mocks, positive + negative)
- [x] Shared contract (`tests/test_purchases.pas`, 43 assertions): cache written
      and read back; cancel and pending leave "not owned"; revoke clears the
      cache; an unregistered id is ignored; the owned-list sync is authoritative
      and reaches the callback; a delivery with no handler set does not crash
- [x] Local-file adapter: buy, reload, still owned; restore after the cache is
      cleared; a refund in the ledger is seen on the next start; memory-only
      ledger survives the re-sync
- [x] Reftests on `feat/purchases` 2026-12-08 (macOS, FPC 3.2.2, Pillow 13 in
      `~/.tina4/pyenv`): `run-raster-tests.sh` 11/0; `run-compliance.sh` 225/0
      on a warm run and on a clean run (no `src/*.ppu`, empty
      `/tmp/tina4-compliance`), matching `main` (225/0). The first run that
      session reported 5 fails (lineheight-rem, opacity, ovf-hidden, ovf-x,
      text-lowercase), which did not reproduce in three later runs; cause not
      identified (logged under Bugs).
- Mutation-proven 2026-12-08: each guarded line (success-only grant, revoke,
  owned-list clearing, unregistered id, ledger write, start re-sync, empty id,
  owned event, memory ledger) was broken and the suite went red.
- [x] CLI (`tests/cli/test_android_billing.sh`, 2026-12-08): 22 fast checks
      (verified fetch, wrong checksum rejected and not cached, tampered cache
      re-fetched, missing artifact fails, lock format, 14 manifest-merge
      rules) plus 8 build checks with `TINA4_TEST_APK=<project>`: the selling
      APK has BillingClient and Tina4Billing and the BILLING permission; the
      plain APK has no billing, gms or androidx classes, no billing manifest
      entries and no billing natives. 30/0. Mutation-proven: checksum check,
      cache re-verify, tools:node remove, permission dedupe, app-attribute
      precedence, and the gate itself (forced on: 3 plain-APK checks red).
- [x] Signed AAB with products builds and passes `bundletool validate`; its
      manifest carries the billing permission, proxy activities and version
      meta-data.
- [ ] iOS simulator with the `.storekit` file: buy, cancel, Ask to Buy pending,
      refund (from Xcode's transaction manager), restore
- [ ] Play: internal testing track with a licence tester: buy, cancel, slow
      card (pending), refund from Play Console shows not owned on next launch
- [ ] Amazon: App Tester on a Fire tablet or emulator: buy, cancel, restore
- Every new Pascal test is proven by mutation (break it, see red, restore).
- Store tests on devices are manual and recorded here with date and device,
  because they need the real store sandboxes.

## Bugs
- [ ] One-off compliance failure (5 pages, 2.4–11% delta) on the first
      `run-compliance.sh` of 2026-12-08; three later runs, including a clean
      one, passed 225/0. Not reproduced yet; watch for it on the next runs.

## Commits
- 2a4b882  Purchases: shared contract, entitlement cache, local-file adapter
- 7559f1f  Purchases: App Store adapter (StoreKit 2) for device and Simulator
- 543124f  Purchases: Google Play adapter, pinned Maven closure, opt-in per app

## Status: In progress
