# ADR-0022: `release check` audits the built artifact and gates `publish`

- **Status:** Accepted (2026-12-17)
- **Date:** 2026-12-17

## Context

Knight's Tour lost two App Review rounds to things visible in the built
Info.plist (background modes) or the upload (no encryption answer). The
source and tina4.json looked right; the problem was in what the CLI produced.
Nobody looked at the built artifact before uploading.

## Decision

- `tina4pascal release check <ios|macos|android>` reads the built IPA, .pkg
  or AAB and compares it with tina4.json and the store rules: version and
  build number, encryption key, background modes, purpose strings, icon,
  signing, target SDK, and debug-only code.
- `release` runs the check after building. `publish` runs it first and
  uploads nothing if any check fails.
- There is no flag to skip it. A failing check is fixed in tina4.json or in
  the build, so the rule stays one line: what fails the check never reaches
  a store.
- Each store rule the check enforces (for example Google Play's minimum
  target SDK) is written once in the CLI and named in the failure message.

## Consequences

- Rejections of the kind Knight's Tour had are caught on the developer's
  machine, in seconds.
- When a store changes a rule, the CLI must be updated before a project can
  publish against the new rule; the failure message says which value to
  change.
- A rule the check gets wrong blocks every publish until it is fixed. Each
  check has its own defect fixture, so a wrong rule shows up in tests.
