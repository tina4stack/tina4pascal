# ADR-0019: Device screen recording over USB, from a small app the CLI builds

- **Status:** Accepted
- **Date:** 2026-12-10
- **Extends:** ADR-0005 (iOS is device-only)

## Context

App Review can ask for "a screen recording captured on a physical device"
(Guideline 2.1). The CLI had screenshots only. Three routes to an iPhone's
screen exist on a Mac:

- `xcrun devicectl device capture screen-record` (CoreDevice). Clean, but
  the device must advertise `com.apple.coredevice.feature.screenrecording`;
  an iPhone 12 Pro on iOS 26.7.3 does not (it lists capturescreenshot only).
- QuickTime's route: allow CoreMediaIO screen-capture devices, and a trusted,
  USB-connected iPhone appears as an external **muxed** capture device,
  model "iOS Device". Works on older iOS. The same Mac also lists the phone's
  Continuity Camera as a video device: picking the wrong one records the room.
- A frame loop over `screenshot ios`: about one frame per 2.5 s. Not a video.

macOS treats the muxed screen device as a camera. It asks for Camera access
only on behalf of an app whose Info.plist declares
`NSCameraUsageDescription`; a bare tool inherits its launcher's identity, and
when the launcher declares nothing (an agent host, some terminals) the request
is denied silently, with no prompt and no entry in Settings.

## Decision

- `tina4pascal record <android|ios> [out.mp4] [--duration N]`, ended by
  `--duration`, Ctrl+C or `tina4pascal record stop`.
- **iOS:** CoreDevice screen-record when the device advertises it. Otherwise
  `tools/ios-record.swift`, built by `setup ios` (or the first `record ios`)
  into `$TINA4_HOME/bin/Tina4Record.app`: an ad-hoc-signed, LSUIElement app
  with its own bundle id and camera purpose string, launched with `open`, so
  macOS asks for "Tina4 Record" by name from any launcher. It selects only
  external muxed "iOS Device" devices, records video frames only (taking the
  sound makes the phone offer a "headphones?" dialog), and writes H.264 .mp4
  with AVAssetWriter.
- **Still screens keep their length.** Both phones send a frame only when the
  screen changes. Frames are written at their own times and the last frame is
  repeated at the stop time; `--duration` counts from the first picture.
- **Android:** `adb shell screenrecord`, pulled to out.mp4; one recording is
  capped at 180 s by the device.
- **Device choice:** a physical device always wins over a booted simulator.
  Physical UDIDs come as 8-4-4-4-12 or 8-16 (A12 and later); the picker had
  matched only the first, so an 8-16 phone fell through to the simulator for
  screenshots, deploys and recordings alike.

## Consequences

- One-time Camera approval for Tina4 Record per Mac; a rebuilt helper
  (changed source) may be asked about again because its ad-hoc signature
  changes.
- iOS recording needs the cable: a Wi-Fi-paired phone does not publish its
  screen as a capture device.
- Tests run on real devices only (`tests/cli/test_record.sh`). A platform
  with nothing attached fails, never skips. The aspect check against
  `screenshot` catches recording a camera; a check against booted simulator
  ids catches recording the simulator.
