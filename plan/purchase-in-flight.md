# One purchase at a time

## Status: Done (approved 2026-12-10, merged 2026-12-10)

## Outcome
Tapping "buy" again while a purchase is already open never starts a second
one: Apple's (or Google's) purchase sheet appears once per purchase.

## Bug (reported 2026-12-10, Knight's Tour build 4, TestFlight on iPhone)
"It unlocked but the purchase button came up a few times."

Cause, from the code:
- `Tina4Store.swift` `buy` has no in-flight check. Every call runs
  `product.purchase()`, so N taps queue N purchase sheets.
- Since PR #49, `buy` first awaits `loaded(id)` when the launch-time load
  failed. That fetch takes a moment with nothing on screen, which invites
  the extra taps.
- The Play and Amazon bridges (`Tina4Billing.java`) have the same gap.
- Knight's Tour shows no feedback between the tap and the sheet.

## Changes
- [x] `ios/app/Tina4Store.swift`: keep the ids being bought. `buy` for an
      id already in flight returns at once (no second sheet, no report: the
      first purchase reports). The id is cleared on every result.
- [x] Play + Amazon `Tina4Billing.java`: one purchase at a time (Amazon's
      results do not always carry the id), cleared by any purchase result and
      Amazon's ALREADY_PURCHASED, with a 60 s safety if no result comes.
- [x] Knight's Tour `KnightUnlock.pas`: on tap, show "Connecting to the
      store…" until the result arrives; ignore taps while it shows (60 s
      safety). knights-move 59379d4, shipped in iOS build 5 and 6.

## Tests (real store, no doubles)
- [x] `tests/ios/storekit`: three `buy` calls at once on a real `SKTestSession`
      → exactly one purchase result. Red without the guard (3, not 1).
      Plus: the next buy works once a purchase answered, and after an
      unavailable one (both red when the guard never clears). 7/7 on iOS
      Simulator and macOS.
- [x] The existing suites stay green: StoreKit 7/7 (iOS + macOS), Android
      billing 45/45 with Play and Amazon APKs built (the Java guard compiles),
      `tina4pascal test` all pass.
- [x] Found while shipping: `release macos`, `publish macos` and `publish ios`
      ended silently (exit 70) when Xcode's export failed. They now print
      Xcode's error; `tests/cli/test_macos_release.sh` 30/30, red before (3).
- Not covered: the Java guard running on a device (no Play/Amazon device
  here); it is compiled into both APKs.

## Ship
- tina4pascal PR; merge on your word.
- Knight's Tour build 5 (iOS + Mac). Swap it into the iPhone version
  before replying to App Review. The Mac version is Waiting for Review with
  build 4: pulling it to swap restarts its place in the queue.
