# Task: Let go of an element before it is freed

**Outcome:** The pointer can move, press or drag at any moment while an app swaps views, removes elements or lays the page out again.

On Windows a program ended with an access violation in `TinaHover`. The element under the pointer had been freed, and the next move of the mouse still used it. Two ways led there:

- **A swapped view.** `TinaSetViewHtml`, `TinaShowView`, a loaded include and `RemoveNode` freed elements that the pointer, a press, a slider, an open date list, a file field or a player still pointed at. The boxes of the last layout pointed at them too, until the next one. Windows paints after the mouse, so a move could come first.
- **Text straight in a flex row.** The layout makes an element of its own for it, and frees it with the next layout. The pointer could rest on that one.

## Scope
- [x] `LetGoOf` drops every reference into what is about to be freed, and the boxes it was laid out in. All places that free elements go through it, `RemoveNode` through the hook `TagGoing`.
- [x] What held the element under the pointer stays hovered, and goes out when the pointer leaves.
- [x] The pointer rests on the row, never on the layout's own element.

## Parity
Shared code: every platform. Suite in CI on macOS and Linux.

## Tests (real)
- [x] `test_held_elements`: swaps, removals and new pages under a pointer, a press, a slider, a list, a date, a file field, a scroller and a player. Freed memory is filled and kept, so a use of it fails every time. Ended with an access violation before.
- [x] Each part of the fix taken out again makes it fail.

## Status: Complete
