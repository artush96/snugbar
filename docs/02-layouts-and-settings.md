# 02: Layouts and settings

**Goal:** the user decides what every zone does, keeps several layouts and swipes between them.

## Data (`Configuration`, saved as `config.json` in Application Support)
- 1 to 20 layouts in the user's order. Each has a name, a grid (3 × 2, 4 × 2 or 4 × 3) and always 12 stored zones, so
  a smaller grid hides zones without losing them.
- A zone has an optional name, an optional icon and an optional action.
- The file has a version. Unknown settings fall back to defaults and unknown actions become empty zones. An unreadable
  or newer file is renamed to `config-unreadable-<time>.json`, never overwritten.
- Deleting a layout also empties the zones that jumped to it. The last layout can't be deleted.
- On or off and the last used layout live in user defaults, because they are not settings the user edits.

## Actions
App, keyboard shortcut, media, volume, brightness, Mission Control, app windows, show desktop, file or folder, website,
Apple Shortcut, go to layout.

## Swipe
- Two fingers moving about 14 mm in one clear direction. One change per touch.
- Left or up is next, right or down is previous. Reversible. Looping is optional.
- Scrolling in the directions used for swiping is blocked during a hold, including the glide afterwards
  (`ScrollFilter`). The event tap may stay on up to 3 seconds after the hold for that. A mouse wheel always works.

## Settings
Key, swipe directions, reverse, loop, first or last used layout, pad position and size, tap feedback, open at login.

## Known limits
- Shortcuts that macOS catches first, such as ⌘Space, can't be recorded. The common list covers them.
- A swipe that starts at the right edge may still open Notification Center.
- The first hold after launch can take slightly over 200 ms to show the pad; later ones are faster. Cause not found yet.
- Open at login should be turned on from the app's final location.

## Hands-on check
- [x] Swiping left, right, up and down changes layout, one per swipe
- [x] The page underneath doesn't scroll during or after a swipe, and scrolls normally afterwards
- [ ] Dragging a layout onto another reorders them, and swiping follows the new order
- [x] Choosing an app and pressing its zone opens it
- [x] Recording a shortcut works, also with the hold key in it
- [x] Dragging a zone onto another swaps them; undo brings it back
- [x] Changes are still there after quitting and reopening
- [x] Each hold key works, and fn doesn't get in the way
- [x] Pad beside the pointer, hidden, and all three sizes
- [x] Brightness, app windows and show desktop work
- [x] An Apple Shortcut runs
- [x] Open at login works after a restart
