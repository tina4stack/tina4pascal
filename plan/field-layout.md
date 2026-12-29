# Task: A letter lays out its field, not the page

**Outcome:** Typing is as quick on a long page as on an empty one.

## Scope
- [x] When the text or the caret of an `<input>` or `<textarea>` changes, only that box is laid out again, where it is.
- [x] The whole page is laid out when the box's height changes, or when a style rule asks for a field's value (`[value=...]`).
- [x] Setting an attribute to the value it already has does nothing.
- [x] A field that fills its line wraps its text at that width, not at 240 px.

A handler of `oninput` that changes the page through the public calls still gets a whole layout, as each of them asks for one.

## Parity
Shared code: every platform. Suite in CI on macOS and Linux.

## Tests (real)
- [x] `test_field_layout`: a letter on a page of 1,500 lines measures 3 texts, the whole page 7,500. Then ten fields (block, percent, flex, grid, password, growing, styled by value) are typed in, with the caret at the start, moved and emptied; each time every text drawn is the same as after a whole layout.

## Bugs
- [x] A letter in a field laid out the whole page: 150 ms a key beside a long text.

## Status: Complete
