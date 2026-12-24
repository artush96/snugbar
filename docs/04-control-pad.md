# 04: Control pad and always on

**Goal:** a layout with buttons on top, a slider at each side and a normal trackpad in the middle, which can work
without holding the key.

## Layout
- A second layout style next to the grid. Both keep their setup when the user switches between them.
- 2 to 4 buttons in the top 20% of the trackpad, about 17 mm. They work like zones: any action, name, icon and width.
- Each side is volume, brightness or off, 9% of the width, about 13 mm. A side that is off belongs to the trackpad.
- New users get it as their first layout. An older settings file gets it once, at the end.

## Rules for a finger (`PadMachine`)
| It lands on | Then | Result |
|---|---|---|
| Trackpad | anything | The whole trackpad is normal until every finger lifts |
| Button | lifts | The action runs |
| Button | moves over 6 mm, or rests over 0.8 s | It steers the pointer; nothing runs |
| Slider | moves over 6 mm up or down | It slides: about 4 mm per step, 16 steps from bottom to top |
| Slider | moves over 6 mm sideways, or rests over 0.8 s | It steers the pointer |
| Any | a second finger lands | Normal trackpad when always on, layout swipe while the key is held |
| Any, within 0.5 s of typing | anything | Normal trackpad |

## Always on
- Off until the user turns it on, for one control pad at a time. A grid can't be always on, because it would leave no
  normal trackpad. Holding the key still opens the other layouts.
- "Go to layout" moves to another control pad until ZonePad restarts. To a grid it only beeps.
- The pad appears for a moment after a button or slide, unless the pad is set to hidden.
- Pauses during sleep, on the lock screen and when another user is active. Starts again 1.5 s after waking.
- A connected or removed trackpad restarts the reading.

## Pointer safety
- The event tap is on only while a finger is on a button or slider, and 0.4 s after a tap, because with tap to click
  macOS sends the click after the finger lifts.
- A timer checks a busy finger four times a second. It lets go after the 0.8 s rest limit, or when the trackpad has
  been silent for 0.5 s.

## Research, 2026-12-24
- Similar apps with always-on edges exist (SlideSense, Edge, Padrail, MacFader and others). They guard against
  palms, typing and several fingers, and SlideSense restarts the trackpad 1.5 s after waking.
- Reading touches all the time cost 0.08 s of CPU in 25 s of use on the owner's Mac.
- Volume is read with CoreAudio and brightness with the private DisplayServices framework, loaded at run time.
  Without it the slider still works and shows no level.

## Known limits
- Three fingers and more still belong to macOS.
- A palm that taps the top or slides along a side quickly can still trigger it.
- Tap to click is off on the owner's Mac, so the late click was only checked with automatic tests.

## Hands-on check
- [ ] Buttons and both sliders work without the key, and while holding it
- [ ] Starting in the middle and moving over a button or slider does nothing special
- [ ] Moving off a button steers the pointer
- [ ] Two-finger scrolling, right click and dragging work everywhere
- [ ] Typing for a few minutes triggers nothing
- [ ] Works after sleep and after unlocking, and does nothing on the lock screen
- [ ] With tap to click on, a tapped button doesn't also click
- [ ] A mouse keeps working while a hand rests on the trackpad
- [ ] Holding the key opens the other layouts, and always on returns afterwards
