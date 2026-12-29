# Task: Text keeps its room and its quotes

**Outcome:** A word in its own font takes the room it is drawn in, and a quote in
a sentence is drawn.

## Scope
- [x] Measure inline boxes, ruby, table cells and buttons in their own family and weight.
- [x] Measure the space before a word in that word's font.
- [x] An inline box wider than the line goes on to the next line, unless `white-space` is `nowrap` or `pre`.
- [x] Keep `"` when a text is split into words.

## Parity
| Surface | iOS | Android | macOS | Linux | Windows |
|---|---|---|---|---|---|
| Layout | shared code | shared code | seen in a snapshot | suite in CI | shared code |

## Tests (real)
- [x] `test_box_fonts`: gaps after code, a heavy word, a table cell and ruby; long code in a narrow line; `nowrap`; quotes with and without a partner.

## Bugs
- [x] `<span style="font-family:monospace;background:#eee">` was measured in the page's font, so the next word was drawn over its end.
- [x] `"hello" there` was drawn as `hello there`: the string list that splits a text into words took the quotes for wrappers.

## Status: Complete
