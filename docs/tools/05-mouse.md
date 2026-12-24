# Tool 5: Mouse (like Scroll Reverser, LinearMouse, Mac Mouse Fix)

**Job:** with a mouse connected, the wheel goes the way I expect and the trackpad stays as it is. macOS has a switch for each,
but both change together.

| | For | Against |
|---|---|---|
| Scroll Reverser | Per device and app, clear, Apache | Only scrolling |
| LinearMouse | Also speed, acceleration, buttons; per display, MIT | Many settings, all technical |
| Mac Mouse Fix | Gestures and smooth wheel | Paid, own licence, no Magic Mouse |

## What we build
1. **Mouse scrolls the other way** (one switch). Sideways scrolling follows, or separately.
2. Lines per wheel click, and no acceleration of the wheel.
3. Pointer acceleration off.
4. Extra buttons: back, forward, Mission Control, any Snugbar action.
5. Hold a key while scrolling: sideways, or zoom.
6. Smooth wheel, as the last step.
7. Exceptions per app. Later per mouse.

## Settings
| Setting | Start value |
|---|---|
| Reverse the wheel | On when the tool is turned on |
| Sideways | Like the wheel |
| Lines per click | As macOS, or 1 to 10 |
| Pointer acceleration | As macOS |
| Button 4, button 5, middle button | Back, forward, as macOS |
| Hold to scroll sideways, hold to zoom | Off |
| Smooth | Off |
| Leave these apps alone | Empty |

## How it works
- An event tap changes wheel events. Wheel events from a mouse are not "continuous", those from a trackpad are. A Magic Mouse
  also sends continuous ones, so there the touches decide, which `TouchReader` can already tell apart by device shape.
- **The tap is on only while a mouse is connected** (IOHID notices). This is the change to the project rule about taps.
- It must fail open like `PointerGuard`: no waiting inside, and macOS switching it off is noticed and shown.
- Scroll events made by Snugbar or by a remote control program are left alone.
- The order with the pad's own scroll filter must be written down and tested: a swipe on the pad is never reversed.
- Acceleration: a value of the pointer system per device. The old value is kept and restored on stop.
- **Off:** no tap, old acceleration back.

## State, 2026-12-24
Built: reversing (also sideways), lines per click, middle button and buttons 4 and 5, exceptions per app.

- Back and forward press ⌘[ and ⌘]. Apps without these shortcuts don't react.
- The tap sits at the session, after the pad's tap, so a swipe on the pad never gets here.
- Not built: Magic Mouse, pointer acceleration, hold to scroll sideways or zoom, smooth wheel, settings per mouse.
- Not tested: a real mouse. None was connected.

## Steps
1. `WheelRules` in the core. 2. Tap with connect and remove. 3. Page with a test area to scroll in. 4. Buttons.
5. Acceleration. 6. Exceptions per app. 7. Smooth wheel.

## Tests
Trackpad, Magic Mouse and wheel events as recorded samples; momentum; app exceptions; tap switched off by macOS; both filters.

## Hands-on check
- [ ] A mouse is reversed, the trackpad isn't, both used in turn within a second
- [ ] A Magic Mouse behaves as chosen
- [ ] Unplugging leaves no tap
- [ ] The pad, its swipes and always on work as before
- [ ] Scroll Reverser is quit during the test, or both reverse and nothing changes

## Decision
Which mouse does the owner use? It decides the first test device.
