# 01: Hold the pad

**Goal:** hold Right Command, touch a zone, lift to run its action.

**In scope:** a fixed 4 × 3 starter layout, the on-screen pad, pointer hold, app, shortcut, media and volume actions,
the permission window, the menu with on and off.
**Out of scope:** editing the layout, other keys, sliders, layouts per app, Magic Trackpad.

## States (`PadMachine`)
| State | Key released | Other key | One new finger | Second finger | Finger lifts |
|---|---|---|---|---|---|
| idle | – | – | – | – | – |
| armed | idle | cancelled | tracking | yielded | – |
| tracking | idle, nothing runs | cancelled | – | yielded | **runs the zone**, armed |
| yielded | idle | cancelled | – | – | armed once all are up |
| cancelled | idle | – | – | – | – |

- Pressing Right Command moves idle to armed, unless another modifier is already down.
- Fingers resting before the key was pressed are ignored until they lift.
- The pad appears after 140 ms, or at once when a finger lands, so quick shortcuts don't flash it.

## Pointer
The pointer is held and clicks are swallowed only in `tracking`. A mouse, scrolling and two-finger gestures keep
working. A timer ends the hold if macOS never reports the key release; sleep and user switching end it too.

## Interface states
Ready, paused, needs permission, trackpad unavailable, pointer hold refused, action failed. Nothing is loaded from a
network, so loading and offline are N/A.

## Privacy
Nothing leaves the Mac and nothing is stored except the on/off switch. ZonePad learns that another key was pressed,
never which one.

## Known limits
- Shortcuts use key positions, so ⌃⌘Q can land on another letter on non-QWERTY keyboards. Fix with the editor (2a).

## Hands-on check
- [ ] Holding Right Command shows the pad; releasing hides it
- [ ] Each of the 12 zones does its job
- [ ] The pointer stays still while a finger is on the pad, and moves normally afterwards
- [ ] Pressing the trackpad on a zone does not click what is under the pointer
- [ ] Right Command-C and other shortcuts still work
- [ ] Two-finger scrolling still works during a hold
- [ ] A light tick is felt when entering a zone
- [ ] Works over a full-screen app
- [ ] Works after sleep
