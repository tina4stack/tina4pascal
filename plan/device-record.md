# Record a device's screen

## Status: Done (approved 2026-12-10, merged 2026-12-10)

## Outcome
`tina4pascal record <android|ios> [out.mp4] [--duration N]` saves a real video
of the app running on a physical device. Without --duration it records until
Ctrl+C or `tina4pascal record stop`. App Review asks for exactly this: a
screen recording from a physical device. Decision record: ADR-0019.

## Found on the way
- `xcrun devicectl device capture screen-record` refuses an iPhone 12 Pro on
  iOS 26.7.3: the phone does not list the screenrecording capability.
- The QuickTime route works on it: once trusted, the phone publishes its
  screen as an external muxed "iOS Device".
- **Bug (fixed here):** `ios_udid` matched only 8-4-4-4-12 UDIDs. The phone's
  is 8-16 (00008101-…), so screenshots, deploys and recordings went to the
  booted simulator. A first "green" iOS run recorded the simulator.
- macOS denies Camera silently to a tool launched by a host without a camera
  purpose string: the recorder had to become its own app (Tina4Record.app).
- Both phones send frames only when the screen changes: a still screen gave
  a 0.2 s video. The last frame is now repeated at the stop time.
- Recording the muxed stream's sound made the phone show a "headphones?"
  dialog: video only.

## Changes
- [x] `record ios`: CoreDevice screen-record when offered, else
      `tools/ios-record.swift` → `$TINA4_HOME/bin/Tina4Record.app`
      (ad-hoc signed, camera purpose string, launched with `open`).
- [x] Clear errors: no device / unknown device (named), camera denied (says
      where to allow it), no picture (unlocked?).
- [x] `record android`: `adb shell screenrecord` (180 s cap), pulled.
      Chained segments for longer recordings: not done (the cap is stated).
- [x] `record stop`; Ctrl+C also finishes and saves.
- [x] `ios_udid`: physical devices first, both UDID shapes.
- [x] `setup ios` builds Tina4 Record; `doctor` reports it.
- [x] Help text, docs/TOOLING-DISTRIBUTION.md, README, ADR-0019, MASTER.md.

## Tests (real devices, no mocks)
- [x] `tests/cli/test_record.sh` (fails, never skips, when a platform has
      nothing attached):
  - ios (iPhone 12 Pro, USB): 21/21. Duration, portrait, aspect equal to
    `screenshot ios`, not black, physical not simulator, `record stop`,
    unknown device.
  - android (emulator tina4-api34-arm64): 19/19, with the screen scrolling
    during the recording.
- [x] Mutation: record a camera instead of the screen → 4 red (landscape,
      aspect).
- [x] Mutation: `ios_udid` as on main → red ("recorded a physical device,
      not a simulator").
- [x] Full suites at HEAD (f3456f1), zero skips: `tina4pascal test` 40/40
      suites, compliance 225/0, raster 11/0, macos release 24/0, StoreKit
      iOS 4/0 and macOS 4/0, android billing 45/0 (Knight's Tour APK),
      record ios 21/0 (iPhone 12 Pro), record android 19/0 (emulator).

## Commits
- f3456f1 CLI: record a device's screen (record android|ios, record stop)
