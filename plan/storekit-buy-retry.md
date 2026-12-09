# Task: StoreKit Buy retries loading the product

**Outcome:** tapping Buy on iOS works even when the product list failed to load
at launch (no network yet, or a new product not yet propagated to TestFlight).
Today the app must be force-quit and reopened before a purchase can succeed.

## Scope
- [x] `ios/app/Tina4Store.swift` `buy(_:)`: when the product is not loaded, ask
      StoreKit for it once more (`Product.products(for: [id])`), report its title
      and price to Pascal, then purchase. Still reports `unavailable` when the
      store has no such product or the retry fails.
- [x] A real StoreKit test target (first iOS Swift tests in the repo):
      `tests/ios/storekit/` (xcodegen project: a minimal host app + XCTest bundle
      compiling the shipped `Tina4Store.swift`), run by `tests/ios/test_storekit.sh`
      on a Simulator.
- [x] Wire `test_storekit.sh` into the docs (README, Conformance harness) next to the other platform tests
      (macOS + Xcode only, like the Android SDK checks).
- [x] `plan/purchases.md`: tick the part of the iOS simulator row this covers.

- [x] `android/stores/play/java/.../Tina4Billing.java` `launch(id)`: same bug
      (reports "product not loaded from Google Play"). Query that product once
      more, then launch the billing flow.

## Parity
| Store adapter | Buy after a failed load |
|---|---|
| App Store (iOS) | ✅ fixed, StoreKit test 4/4 |
| Google Play | ✅ fixed; compiled in the Play APK build (test_android_billing.sh with TINA4_TEST_APK: 45/0). Runtime on a Play device not yet run |
| Amazon | ✅ no bug: `PurchasingService.purchase(sku)` needs no loaded product |

## Tests (written first, real StoreKit: `SKTestSession` with a `.storekit` file, no doubles)
The C callbacks `tina4_purchase_*` are implemented in the test bundle and record
what the bridge sends to Pascal; StoreKit itself is Apple's local test store.
- [x] Load fails (simulated `loadProducts` network error), then Buy loads the
      product, reports its price and reaches `Product.purchase()`. Red on the old code
      ("product not loaded from the App Store"). The purchase call itself is failed by
      the StoreKit harness (`.purchase` simulated error): a real purchase sheet asks for
      an Apple Account in the Simulator and blocks the run.
- [x] Load fails and the retry also fails: Buy reports `unavailable`, no crash.
- [x] Buy for an id the store does not sell reports `unavailable`.
- [x] Normal path still works: load succeeds, Buy reaches the purchase without a second query.
- [x] Mutation proof: run on the old code: test 1 red, the other 3 green; with the fix 4/4,
      0 skipped (iPhone 18 Pro Simulator, iOS 27.1, Xcode 27.2).

## Bugs
- [x] Buy after a failed product load fails until the app restarts (found in
      TestFlight on Knight's Tour, build 3, 2026-12-09).

## Commits
- eb78c39  Buy retries loading the product when the launch-time load failed

## Status: Complete (Play runtime on a device not yet run)
