# 01: Hold the pad

**Goal:** hold Right Command, touch a zone, lift to run its action.

**In scope:** a fixed 4 × 3 starter layout, the on-screen pad, pointer hold, app, shortcut, media and volume actions,
the permission window, the menu with on and off (since replaced, see `05-clipboard-history.md`).
**Out of scope:** editing and other keys, which came with `02`, and sliders and Magic Trackpad, which came with `03`.

## States (`PadMachine`)
| State | Key released | Other key | One new finger | Two fingers | Third finger | Finger lifts |
|---|---|---|---|---|---|---|
| idle | – | – | – | – | – | – |
| armed | idle | cancelled | tracking | swiping | yielded | – |
| tracking | idle, nothing runs | cancelled | – | swiping | yielded | **runs the zone**, armed |
| sliding | idle | cancelled | – | yielded | yielded | armed, nothing runs |
| swiping | idle | cancelled | – | after 14 mm: **changes layout**, yielded | yielded | yielded, or armed if both lift |
| yielded | idle | cancelled | – | – | – | armed once all are up |
| cancelled | idle | – | – | – | – | – |

- Pressing Right Command moves idle to armed, unless another modifier is already down.
- Fingers resting before the key was pressed are ignored until they lift.
- The pad appears after 140 ms, or at once when a finger lands, so quick shortcuts don't flash it.

- With "Touched button" only the part in use is shown (`TouchShow`): from landing on it until 0.85 s after a tap, a slide or a
  change of layout. A button that didn't run goes at once. Always on shows it after the tap, never while it is only touched.
- `sliding` starts from `tracking`, only for a finger that landed on an edge set up as a slider. See `03`.

## Pointer
The pointer is held and clicks are swallowed only in `tracking` and `sliding`. A mouse, scrolling and two-finger gestures keep
working, except where `02` uses them. A timer ends the hold if macOS never reports the key release; sleep and user switching end it too.
macOS reports a tap as disabled even when Snugbar turned it off itself. Answering that report by turning it off again
loops forever and burns CPU, so `PointerGuard` only acts when the state really differs.

## Interface states
Ready, paused, needs permission, trackpad unavailable, pointer hold refused, action failed. Nothing is loaded from a
network, so loading and offline are N/A.

## Privacy
Nothing leaves the Mac. See `PRIVACY.md` for what is stored. Snugbar learns that another key was pressed,
never which one.

## Hands-on check
- [x] Holding Right Command shows the pad; releasing hides it
- [x] Each of the 12 zones does its job
- [x] The pointer stays still while a finger is on the pad, and moves normally afterwards
- [ ] Pressing the trackpad on a zone does not click what is under the pointer
- [ ] Right Command-C and other shortcuts still work
- [ ] A light tick is felt when entering a zone
- [ ] Works over a full-screen app
- [ ] Works after sleep
