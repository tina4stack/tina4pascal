# Task: write, stream, pick and film on the desktop

**Outcome:** a desktop app can hold a text conversation: type into a field the way the OS does, show a reply while it
arrives, keep its place in a list that grows, and take a file or a camera picture.

## Scope
- [x] `TTina4SSE.Post`: an event stream as the answer to a POST. Chunked replies are decoded, a refusal comes back
      with its status and body, `Close` cuts a quiet connection at once, and a POST is never repeated by itself
- [x] `<input>` / `<textarea>`: the caret moves (arrows, Home, End, click), backspace and delete take whole UTF-8
      letters, paste is one edit, a long line follows the caret, a textarea wraps
- [x] `onenter="action()"`: Enter runs it; Shift+Enter is a new line in a textarea
- [x] A scroller keeps its place when the page is laid out again; `TinaScrollToEnd`, `TinaAtEnd`, `TinaScrollTop`
- [x] `OnAppTick`: the program's own work between events, on all three desktops; HTTP replies are pumped there too
- [x] `Tina4PickFile` on all three; `<input type=file>` opens it and fires `onchange`
- [x] macOS: Cmd+V, Option letters, an app menu with Quit, and a live `<camera-view>` with `Tina4CameraFrame`
- [x] `--script`: `tap ID`, `wait MS`, `until ID TEXT`, `limit MS` (how long an `until` waits)
- [x] `<textarea>` keeps its CSS height, shows the lines that fit, scrolls under the wheel and after the caret, and
      measures in its own font
- [x] `TinaScrollToEnd` takes more than one scroller to its end in a frame
- [x] A script that fails says why where there is no console
- [x] Linux: rounded borders are round, and rounded corners are smooth
- [x] `TinaSetAttr`: change one attribute without replacing the element

## Parity
| Surface | macOS | iOS | Android | Windows | Linux |
|---|---|---|---|---|---|
| Streamed POST | ✅ | ✅ same unit | ✅ same unit | ✅ | ✅ |
| Caret, wrapping, kept scrolling | ✅ | ✅ same unit | ✅ same unit | ✅ | ✅ |
| Keys and paste from the OS | ✅ | unchanged | unchanged | ✅ compiled, not tried by hand | ✅ compiled, not tried by hand |
| App tick | ✅ | — | — | ✅ | ✅ |
| Pick a file | ✅ | as before | as before | ✅ not tried by hand | ✅ zenity, not tried by hand |
| Live camera | ✅ | as before | as before | — | — |

## Tests (real)
- [x] `tests/test_sse_post.pas`: 11 checks against a server inside the test that cuts its chunks in awkward places.
      With the chunk decoder taken out, 3 fail
- [x] `tests/test_textedit.pas`: 39 checks; the 6 on a tall textarea and the one on two lists failed before the change
- [x] `tests/test_app_layout.pas`: 11 checks on the frame of an app: a bar, a list that scrolls, a line to write in. Before the
      fixes below 4 of its first 7 failed
- [x] All 225 picture comparisons still match
- [x] `tools/tina4pascal test` on macOS, with `interact`, `sse`, `sse_post` and `textedit` now in the list
- [x] CI builds the starter's window on Linux and runs it, headless and live

## Bugs
- [x] Backspace took one byte, so an accented letter broke
- [x] A scrolled list jumped to its top at every layout
- [x] The box being dragged was used after a layout had freed it
- [x] The Mac window drew only for tick answer 1, so what asked for 2 stood still
- [x] Linux had no keyboard, no wheel, and no timers between events
- [x] A long list in a column of set height pushed what is under it off the page, where the list should give way and scroll
- [x] Margins in a row of flex items were not counted, so the last one hung over the edge
- [x] A flex item wrapping one padded block was measured without the padding, and got squashed
- [x] Lines under one another in a flex item were measured as if they stood in a row, so it came out too wide
- [x] A picture given only a height had no width inside a flex item
- [x] A field lost its caret when any other part of the page was replaced
- [x] A tap on a link inside `user-select: text` was taken for the start of a selection, and did nothing

## Status: Complete
