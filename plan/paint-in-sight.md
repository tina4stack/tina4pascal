# Task: Draw only the lines in sight

**Outcome:** A long block of text costs a screenful of drawing a frame, not all of it.

## Scope
- [x] Skip a run of text that is above or below the view, by the rule and the margin whole boxes are skipped by.
- [x] Draw everything while text is selected, in a modal, for turned or scaled text, and for a picture of the whole page.

## Parity
| Surface | iOS | Android | macOS | Linux | Windows |
|---|---|---|---|---|---|
| Painting | shared code | shared code | measured in a window | suite in CI | suite in CI |

## Tests (real)
- [x] `test_paint_in_sight`: one block of 2,000 lines at its top, its middle and past its end; the whole page; a block moved into sight; a short page.

## Bugs
- [x] One block of 2,000 lines called `DrawText` 2,000 times a frame, so a window with a long text open used a whole processor core for its caret alone.

## Status: Complete
