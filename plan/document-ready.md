# Task: Document-ready event for apps

**Outcome:** an app can register code that runs once each time a page's DOM is
loaded, before that page is first laid out and painted. Today an app's state is
only applied to the DOM inside an action handler. So the first frame shows the
template's defaults until the user taps something, and anything an app starts on
its first refresh (for example a store connection) waits for that first tap.

## Design

- `Tina4Events`:
  - `OnDocumentReady(Proc)` registers a `procedure`. Several procs can be
    registered; they run in registration order.
  - `FireDocumentReady` runs them.
- `Tina4Interact.ParseDoc` (every shell loads pages through it: Cocoa, iOS
  device, iOS Simulator, Android, Windows and Linux) sets `BuiltinsRoot` to the
  new DOM, calls `FireDocumentReady`, and only then builds the layout. The first
  paint therefore shows what the ready procs set. `BuiltinsDirty` is cleared,
  because the build already reads the mutated tree.
- It runs on every new document (each `ParseDoc`), not only the first. It does
  not run for a relayout of the same DOM (`LayoutDoc`).
- `--dump-html` is unchanged: it writes the template source (`TinaCurrentHtml`),
  not the live DOM.
- `<include src>` content arrives asynchronously after the ready event, so ready
  procs see the page without it.

## Scope
- [ ] `tests/test_document_ready.pas`: real `Tina4Interact` pipeline on the raster canvas (written first, red on old code)
- [ ] `Tina4Events`: OnDocumentReady / FireDocumentReady
- [ ] `Tina4Interact.ParseDoc`: fire before the layout build
- [ ] Unit gate in `tools/run-compliance.sh` runs the new test
- [ ] Full unit gate plus CLI tests green at HEAD

## Parity
tina4pascal only (the native shells). tina4-js apps already get this from the
browser's own load order. The Windows CLI is not involved.

| Shell | Uses ParseDoc | Covered |
|---|---|---|
| macOS (Cocoa) | yes | ✅ (shared path) |
| iOS device / Simulator | yes | ✅ (shared path) |
| Android | yes | ✅ (shared path) |
| Windows / Linux | yes | ✅ (shared path) |

## Tests (written first, real: no mocks, positive and negative)
- [ ] registering a proc does not run it: nothing fires before a document is parsed
- [ ] the first frame of a new document runs the proc exactly once
- [ ] a DOM change made by the proc is in the FIRST layout (its text is in the box tree on frame 1)
- [ ] later frames and relayouts of the same document do not run it again
- [ ] a new document (TinaSetHtml again) runs it again
- [ ] two registered procs both run, in registration order

## Bugs
- [ ] An app's free-tier limits show only after the first tap (found while preparing a store review screenshot)

## Commits

## Status: In Progress
