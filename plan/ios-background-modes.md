# iOS background modes only when the project asks

## Status: Done (approved 2026-12-15, merged 2026-12-15 as 57074bc)

Decision: ADR-0021.

## Outcome
An iOS app declares background audio or background location only when its
`tina4.json` asks for it. An app that asks for neither, like Knight's Tour,
gets no `UIBackgroundModes` key, so App Review no longer rejects it under
Guideline 2.5.4.

## Why (App Review, 10 Dec 2026, Knight's Tour build 6)
Rejected under Guideline 2.5.4, twice:
- "declares support for location in the UIBackgroundModes key ... unable to
  locate any features that require persistent location";
- "declares support for audio in the UIBackgroundModes key ... unable to play
  any audible content when the app is running in the background".

## Today
- `ios/app/Info.plist` (the host every iOS app is built from) hard-codes
  `UIBackgroundModes = [audio, location]` for every app (added for the
  background capture and background location work, c79bc81 and ac0d36e).
- `tina4_ios_location_start_background` (ios/app/Tina4Location.m) sets
  `allowsBackgroundLocationUpdates = YES` without checking. Once the
  `location` mode is no longer always declared, that call raises an
  exception and the app crashes, so it must be guarded.

## Changes
- [x] `ios/app/Info.plist`: remove `UIBackgroundModes`.
- [x] tina4.json `"ios": {"backgroundModes": ["audio", "location"]}`: the
      project's own list. `build ios` / `release ios` write exactly those
      into the app's Info.plist; no list means no key. Only `audio` and
      `location` are accepted (the two the runtime uses); anything else
      stops the build with a message.
- [x] `Tina4Location.m`: background location checks the app's
      `UIBackgroundModes` first. Not declared: no exception; the page gets
      an error result ("background location not enabled: add "location"
      to ios.backgroundModes in tina4.json") and foreground location still
      works.
- [x] Background capture (audio mode): no code change. Without the mode,
      capture stops when the app is backgrounded, as iOS does for any app;
      document it.
- [x] Docs: TOOLING-DISTRIBUTION.md (iOS section) and the capture /
      location docs: name the setting each feature needs.
- [x] Knight's Tour: no setting needed. Bump `versionCode` to 7, build,
      upload, resubmit with a reply to App Review.

## Not changed
- The camera, microphone and location permission texts stay in the
  template. The runtime links those APIs into every app, and App Store
  Connect rejects an upload whose binary references them without a
  purpose string (ITMS-90683). App Review did not raise them.
- macOS: the Mac build has no background modes.

## Tests (real builds and a real device, no doubles)
- [x] `tests/cli/test_ios_build.sh`: no setting → no `UIBackgroundModes`;
      `["location"]` → exactly `location`; `["audio","location"]` → both;
      `["gps"]` → the build stops with the message.
- [x] Background location without the mode: a fixture app on the iPhone 12
      Pro calls background location; it does not crash and the page shows
      the "not enabled" error (checked through `tina4pascal script`).
      With the mode, background updates start as before.
- [x] Mutation: hard-code the old `[audio, location]` → the "no setting"
      check goes red; drop the guard → the device test crashes.
- [x] Full suites at HEAD, zero skips.

## Release (Knight's Tour)
- [x] Build 7 from tina4pascal main after merge; check its Info.plist has
      no `UIBackgroundModes` and `ITSAppUsesNonExemptEncryption = false`.
- [x] Upload (`publish ios`), attach build 7 to iOS 1.0.0, reply to App
      Review: "Removed the audio and location background modes; the app
      uses neither." You press Resubmit.

## Results
- Also fixed: the simulator host (ios/sim/App) never declared the mode, so
  background location crashed there too; same guard.
- Docs: one table of every tina4.json store switch, plus the App Review
  rejections so far and how to avoid them (TOOLING-DISTRIBUTION.md); IOS.md
  permissions rows; the developer skill points at both.
- Red first: ios build 3 failed on main.
- Device (iPhone 12 Pro, tests/ios/test_background_location.sh): 7/7. No mode:
  answers `unavailable` with the reason, app keeps running. With the mode:
  `started`, app keeps running.
- Mutation: the old template restored → ios build 6 red. Guard always
  "allowed" → the iPhone app dies with NSInternalInconsistencyException
  (CLClientIsBackgroundable), 3 red.
- Full suites at HEAD, zero failures, zero skips: `tina4pascal test` 39/39,
  compliance 225/0, raster 11/0, icons 33/0, macos release 33/0, ios build
  12/0, StoreKit iOS 7/0 and macOS 7/0, android billing 46/0.

## Commits
- 12f29d4 iOS: background modes only when tina4.json asks (PR #58, merged 57074bc)

## Release
- Knight's Tour 1.0.0 (7), knights-move c8523e0: the uploaded IPA has
  CFBundleVersion 7, ITSAppUsesNonExemptEncryption false and no
  UIBackgroundModes. Processed with no compliance question; attached to iOS
  1.0.0 with a 2.5.4 note in the review notes. The developer pressed Update
  Review and sent the reply on 2026-12-15: Waiting for Review.
