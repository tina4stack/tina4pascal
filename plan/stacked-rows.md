# Task: A flex item with a row in it is as wide as its widest part

**Outcome:** An item that holds parts under one another is measured by its widest part, also when a part is a flex box.

## Scope
- [x] `StacksBlocks` counts a flex box as one of the parts.
- [x] `FlexW` measures a flex box: its items side by side with their gaps, or the widest of a column. Items may be flex boxes, have a width of their own, padding, borders and margins; hidden and absolute ones don't count.

## Parity
Shared code: every platform. Suite in CI on macOS and Linux.

## Tests (real)
- [x] `test_stacked_rows`: nine shapes, each with its expected width in measured text, and no line wrapped. All but two blocks were wrong before.

## Bugs
- [x] A heading row above a text made a box as wide as both side by side.
- [x] A block with nothing but a row in it left the gap out, or was too narrow for the row.

## Status: Complete
