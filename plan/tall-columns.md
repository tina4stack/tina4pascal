# Task: A column in a row is as tall as the row

**Outcome:** A list at the side of a page, or a page beside it, fills the height of its row. What grows in it grows, what scrolls in it scrolls.

## Scope
- [x] `LayoutFlex`: in a row of a set height, a stretched column is laid out again at that height. Before, it was laid out at its natural height and only its box was made taller.
- [x] Margins, an explicit height and `align-self` other than stretch count as before.

## Parity
Shared code: every platform. Suite in CI on macOS and Linux.

## Tests (real)
- [x] `test_app_layout`: a short column and a long one in one row. Three of the four new checks were wrong before.

## Bugs
- [x] A long list pushed the parts under it out of the window.
- [x] A short list left its column ending in the middle of the page.

## Status: Complete
