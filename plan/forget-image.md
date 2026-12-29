# Task: A picture an app is done with gives its memory back

**Outcome:** An app that shows ever new pictures (a chat, a gallery) doesn't grow with each of them.

Every canvas keeps an opened picture until the program ends, so that drawing it again costs nothing. `TinaForgetImage(Src)` lets go of one.

## Scope
- [x] `TTina4Canvas.ForgetImage`, for the pictures the shared WebP reader opened.
- [x] The same on macOS, Windows and Linux.
- [ ] iOS and Android: they still keep every picture (the call does no harm there).

## Tests (real)
- [x] `test_forget_image`: opened, kept, forgotten, opened again; twice and unknown ones; one still on the page is opened again, and is gone when its file is.
- [x] The three desktop canvases compile in CI.
- [x] On macOS, eight chats of three pictures each: 122 MB before, 32 after. Most of that was not pictures: `--script` never emptied the autorelease pool, which now happens after each frame, as the event loop does.

## Status: Desktop complete
