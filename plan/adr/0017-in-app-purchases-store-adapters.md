# ADR-0017: In-app purchases: one portable contract, a store adapter per platform

- **Status:** Accepted
- **Date:** 2026-12-08

## Context

Apps built on the engine need to sell one-off products (typically a single
"unlock everything" purchase in a free download) on the App Store, Google Play
and the Amazon Appstore. Each store has its own SDK, threading model and
receipt format, and none of them exists on desktop or in headless test runs.
Plan: [`plan/purchases.md`](../purchases.md).

Platform facts that shaped this (checked 2026-12-08):

- StoreKit 2 is Swift-only. The iOS host is Objective-C, and original StoreKit
  (`SKPaymentQueue`) is deprecated.
- Google Play requires Billing Library 8 or later for new apps and updates from
  31 August 2026. It is an AAR with transitive dependencies, which the
  gradle-free build (ADR-0006) cannot pull today.
- Amazon closed its Appstore on non-Amazon Android devices on 20 August 2025.
  It remains on Fire tablets and Fire TV.

## Decision

`src/Tina4Purchases.pas` is the only API apps use. It holds no platform types.
It owns the product list, the callback, and the entitlement cache, kept in the
persistent key-value store under `tina4.purchase.<id>`. Each store is an
adapter of three procedures (start, buy, restore) installed with
`Tina4SetPurchaseAdapter`, and reports back through
`Tina4PurchaseDeliver` / `DeliverProduct` / `DeliverOwned`. The store's owned
list is authoritative and replaces the cache on every start, so a refund is
seen on the next launch.

- **iOS:** `ios/app/Tina4Store.swift` (StoreKit 2) exports C functions with
  `@_cdecl` and calls back through C declarations in `Tina4Store.h`. This is the
  one Swift file in the Objective-C host. The Simulator project links the same
  file.
- **Desktop and headless:** `Tina4PurchasesLocal` plays the store with a
  ledger file next to the store file (in memory for headless runs), installed
  by `Tina4App` when no store adapter is present. It is a real adapter that
  ships, so app tests exercise buy, restore and refund without mocks.
- **Android:** a Play adapter and an Amazon adapter, chosen at build time
  (one APK per store). Dependency handling and the pay-for-what-you-use gate
  are ADR-0018.

## Consequences

- Apps write purchase logic once, and test it on desktop and in the portable
  suite with the local adapter.
- Ownership survives offline launches. A purchase that is refunded while the
  app is closed is removed at the next start, through the `tpeOwned` event.
- There is no receipt server. Verification is on device (StoreKit 2 signed
  transactions, Play purchase state). An app that needs server-side checks
  adds them itself.
- `tcsPending` is now a capability status for every capability, not just
  purchases.
- The iOS project now compiles Swift (`SWIFT_VERSION`, a bridging header). If
  you remove the Swift file, StoreKit 2 is gone and only the deprecated API is
  left.
- If you are tempted to call a store SDK from app code directly: the cache,
  refund handling and the desktop and test path then have to be rebuilt in
  every app.
