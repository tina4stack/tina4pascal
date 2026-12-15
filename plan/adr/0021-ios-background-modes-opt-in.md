# ADR-0021: iOS background modes are opt-in per project

- **Status:** Accepted
- **Date:** 2026-12-15

## Context

The iOS host template declared `UIBackgroundModes = [audio, location]` for
every app, so background capture and background location worked without
setup. App Review requires every declared background mode to be used by a
feature it can find (Guideline 2.5.4) and rejected Knight's Tour build 6,
a puzzle that uses neither.

Turning on background location updates in code while the `location` mode is
not declared raises an exception on iOS.

## Decision

- The template declares no background modes.
- `tina4.json` `"ios": {"backgroundModes": [...]}` lists the modes a project
  needs; only `audio` and `location` are accepted. The CLI writes exactly
  that list.
- The runtime checks the declared modes before asking for background
  location and reports an error to the page when the mode is missing,
  instead of crashing.
- Permission texts (camera, microphone, location) stay in the template:
  the runtime references those APIs in every binary, and an upload without
  their purpose strings is rejected.

## Consequences

- A store app declares only what it uses; apps that need background work
  add one line to `tina4.json`.
- An existing app that relied on the old defaults loses background capture
  or location until it adds the setting; the error message names it.
