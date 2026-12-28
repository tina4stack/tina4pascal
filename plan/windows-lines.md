# Task: Lines on Windows

**Outcome:** SVG strokes, canvas strokes and every other line show in a real
window on 64-bit Windows.

## Scope
- [ ] Hand Direct2D its points by value in a 64-bit program.
- [ ] A test that reads a real window back from the desktop, run by CI.

## Parity
| Surface | iOS | Android | macOS | Linux | Windows |
|---|---|---|---|---|---|
| Lines | unaffected | unaffected | unaffected | unaffected | Direct2D canvas fixed, GDI+ was right |

## Tests (real)
- [ ] `test_d2d_lines`: a control square, one line, a corner, and nothing anywhere else.

## Bugs
- [ ] `DrawLine` and `BeginFigure` passed the address of each point. That was found
  right for 32-bit. A 64-bit program passes a point of two singles by value, so the
  line went somewhere else and icons drawn with strokes were blank. Headless
  snapshots use the GDI+ canvas and looked right.

## Status: In progress
