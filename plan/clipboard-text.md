# Task: Text an app copies arrives letter for letter

**Outcome:** `TinaCopyText` puts any text on the clipboard as it is: accents, signs, emoji and half a megabyte of it.

On macOS an app opened from the Dock has no language set, and `pbcopy` then read UTF-8 as something else: "Café" was pasted as "Caf√©". On Linux the text stood on a command line, where every user of the machine could read it and a long one didn't fit, and without a helper program nothing was copied.

## Scope
- [x] macOS: the text goes to `pbcopy` through a pipe, with its encoding named.
- [x] Windows: the system's own call, with a window of its own to own the clipboard when the app has none in front.
- [x] Linux: `wl-copy`, `xclip` or `xsel` read it from a private file that is deleted after. In an X11 window the app owns the selection itself, so it needs none of them.
- [x] `--script`: a clipboard of its own, so a test leaves the user's alone, and `copied FILE` writes down what is on it.

## Tests (real)
- [x] `tests/cli/test_clipboard.sh`, macOS: short text and 500 KB, compared byte by byte. The short one failed before.
- [x] X11: short, long, the list of formats, and another program copying afterwards.
- [x] Windows (under Wine): short and long, twice each.
- [ ] A real Windows desktop and Wayland haven't been tried.

## Status: Complete, but for the two desktops above
