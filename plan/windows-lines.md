# Task: Lines on Windows

**Outcome:** SVG strokes, canvas strokes and every other line show in a real
window on 64-bit Windows.

## Scope
- [x] Hand Direct2D its points by value in a 64-bit program.
- [x] A test that reads a real window back from the desktop, run by CI.

## Parity
| Surface | iOS | Android | macOS | Linux | Windows |
|---|---|---|---|---|---|
| Lines | unaffected | unaffected | unaffected | unaffected | Direct2D canvas fixed, GDI+ was right |

## Tests (real)
- [x] `test_d2d_lines`: a control square, one line, a corner, and nothing anywhere else.

## Bugs
- [x] `DrawLine` and `BeginFigure` passed the address of each point. That was found
  right for 32-bit. A 64-bit program passes a point of two singles by value, so the
  line went somewhere else and icons drawn with strokes were blank. Headless
  snapshots use the GDI+ canvas and looked right.

## Commits
- The test alone: control square found, 0 dark pixels for both lines (CI, windows-latest).
- The fix.

## Status: Complete
