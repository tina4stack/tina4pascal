# Declare encryption use in the build

## Status: Done (approved 2026-12-10, merged 2026-12-10)

Decision: ADR-0020.

## Outcome
A project states its export-compliance answer once in tina4.json, and every
iOS and Mac build carries it, so App Store Connect stops asking the
encryption questions for each upload ("Missing Compliance").

## Today
- iOS builds have no `ITSAppUsesNonExemptEncryption` key, so every upload
  needs the questions answered by hand (Knight's Tour build 5: Missing
  Compliance).
- `release macos` hard-codes `<false/>` for every app. That makes a legal
  declaration on the developer's behalf; an app that does use non-exempt
  encryption would be declared wrongly.

## Changes
- [x] tina4.json: `"usesNonExemptEncryption": false | true`. The developer's
      own answer; the CLI never guesses it.
- [x] `build ios` / `release ios`: write `ITSAppUsesNonExemptEncryption` into
      the app's Info.plist when the key is set; leave it out when unset
      (App Store Connect asks, as today).
- [x] `release macos`: the same rule, replacing the hard-coded `false`.
- [x] Docs: TOOLING-DISTRIBUTION.md (iOS and Mac sections).
- [x] Knight's Tour tina4.json (confirmed by the developer; knights-move ed41a2d): `"usesNonExemptEncryption": false` (the
      answer given for builds 1 to 4: no encryption beyond Apple's own).

## Tests (real builds)
- [x] `tests/cli/test_macos_release.sh`: set false → key is `false`;
      set true → `true`; unset → no key (red today: always false).
- [x] New `tests/cli/test_ios_build.sh`: `build ios` of a fixture (no
      signing), the same three cases on the built app's Info.plist.
- [x] Mutation: drop the write → the set cases go red.

## Results
- Rule: true → `true`, false → `false`, not set → no key; anything else
  stops the build before compiling. Decision: ADR-0020.
- Red first on main: macos release 3 failed, ios build 3 failed.
- Mutation (key writes removed): macos release 2 red, ios build 2 red.
- Full suites at HEAD, zero failures, zero skips: `tina4pascal test` 39/39
  suites, compliance 225/0, raster 11/0, icons 33/0, macos release 33/0,
  ios build 8/0, StoreKit iOS 7/0 and macOS 7/0, android billing 46/0
  (Knight's Tour APK). Not run: record ios/android (needs a device; the
  change does not touch `record`).

## Commits
- 2555b1c CLI: export compliance from tina4.json (PR #56, merged 541cc10)
