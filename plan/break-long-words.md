# Task: A long word stays inside its box

**Outcome:** With `overflow-wrap:break-word` a row of forty emoji, a long link or a hash goes on to the next line, and no character a reader sees as one is cut in two there.

## Scope
- [x] The break falls between whole characters: an emoji with its colour, skin tone or joined parts, a flag, a key, a letter with accents apart (`SeenCharLen`).
- [x] `white-space:pre-wrap` and `pre-line` break a long word too. They ignored the rule, so a long line of code ran out of its box.
- [x] `white-space:pre` still never breaks.

## Tests (real)
- [x] `test_break_word`: 23 checks, 7 of them red before. What shouldn't break (no rule, `pre`, words that fit) and bytes that are no text are in it as well.

## Status: Complete
