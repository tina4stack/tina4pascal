# ADR-0020: Export compliance is the developer's answer, stated in tina4.json

- **Status:** Accepted
- **Date:** 2026-12-10

## Context

App Store Connect asks every build whether the app uses non-exempt
encryption, unless the app's Info.plist carries
`ITSAppUsesNonExemptEncryption`. Until it is answered, the build shows
"Missing Compliance" and cannot go to testers or review.

- iOS builds carried no key, so every upload was answered by hand
  (Knight's Tour builds 1 to 6).
- `release macos` hard-coded `<false/>`. That is a legal declaration made
  on the developer's behalf. For an app that does use non-exempt encryption
  it is wrong.

Whether an app uses encryption is a fact about the app (its own crypto, the
libraries it links, what it sends), not something the CLI can find out from
the build. HTTPS through the OS is exempt; custom or bundled crypto may not be.

## Decision

- `tina4.json` `"usesNonExemptEncryption": true | false` is the developer's
  answer. `build ios`, `release ios` and `release macos` write it as
  `ITSAppUsesNonExemptEncryption` with that value.
- Not set: no key. App Store Connect asks, as before. The CLI never
  defaults it, on either platform.
- Any other value (`"yes"`, `"no"`, a number) stops the build with a
  message, before compiling.

## Consequences

- One line in `tina4.json` ends the per-upload question for both stores.
- A Mac app that relied on the old hard-coded `false` now gets no key until
  its developer states the answer; App Store Connect asks for that build.
- Tests: `tests/cli/test_macos_release.sh` and `tests/cli/test_ios_build.sh`
  build real apps for true, false and unset, and check a bad value is refused.
