# Task: a tap survives a small finger roll

**Outcome:** taps on a real phone land every time. The engine treated any
movement over 4 CSS px between touch-down and release as a drag and dropped the
tap, even when iOS had already recognised it as a tap (UIKit allows ~10pt,
Android's touch slop is 8dp). A real fingertip often rolls 4-10pt; the
Simulator's mouse never moves, so it only showed on devices.

## Scope
- [x] `src/Tina4Interact.pas`: one `TAP_SLOP = 10` constant replaces the
      literal 4 in the drag check of `TinaTouch`.

## Parity
| Host | Path | Status |
|---|---|---|
| iOS | down/move from UIKit, up from the tap recogniser, all into `TinaTouch` | ✅ fixed by the shared check |
| Android | raw MotionEvents into `TinaTouch` (CSS px = dp) | ✅ same check |
| Desktop (mouse) | same `TinaTouch` | ✅ a click that wobbles up to 10px still clicks; text selection has its own path |

## Tests (real engine, tests/test_interact.pas)
- [x] Down, a 6px roll, up: the checkbox toggles. Red on the old code
      (42/43), green with the fix (43/43).
- [x] Down, a 20px drag, up: the checkbox does not change (a drag stays a scroll).

## Bugs
- [x] Missed taps on a real device (found on Knight's Tour TestFlight build 3,
      2026-12-09).

## Commits
- e4d11d1  A tap survives a small finger roll (tap slop 4 -> 10 CSS px)

## Status: Complete
