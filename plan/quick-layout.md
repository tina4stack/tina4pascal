# Task: A layout works each thing out once

**Outcome:** A page that changes many times a second, such as text that streams in, keeps up. Nested flex boxes no longer make a layout slow.

A layout measures a box at every level around it, and each time it worked out the box's style and measured its words again. In a page of 130 tags that was 1,311 styles for one change.

## Scope
- [x] `TComputedStyle.ForTag`: within one `Build`, a tag's style is kept for the same parent style and sheet. Outside a layout nothing is kept.
- [x] `TTina4Canvas.Measure`: remembers what `MeasureText` said, for text, size, styles, family, weight and letter spacing. 4,096 places.
- [x] It forgets at each layout of a page with `@font-face` (its fonts may have come in) and when the density changes.

## Parity
Shared code: every platform.

## Tests (real)
- [x] `test_quick_layout`: the same boxes with and without, 262 styles where it was 1,311, only new words measured, and every change between two layouts is seen.
- [x] All 525 HTML pages in the repository, painted with and without on the raster canvas: not a pixel differs.
- [x] An app window on macOS, a paragraph growing by 100 words a second: 93 ms from one change to the next idle moment before, 37 after.

## Bugs
- [ ] Seen on the way, not from this: a percentage inside `calc()` in `padding` isn't resolved, and the box gets a width of -100,000.

## Status: Complete
