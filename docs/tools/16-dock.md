# Tool 16: Dock (like ZincWolf Dock)

**Job:** the Dock shows more than icons.

| | For | Against |
|---|---|---|
| ZincWolf Dock | 49 widgets, up to nine Docks, shares data with its other apps | No trial, one Mac per licence |
| uBar | Taskbar, previews, several screens | $39, macOS 26 or later |
| DockDoor | Adds previews to Apple's Dock, GPL-3.0 | Needs Screen Recording |

## State, 2026-12-25
The owner chose the full replacement (stage C). Files: `DockRules` in the core (items, tiles, layout, order), `AppleDock` (the only part that
changes Apple's Dock, and its guard), `Dock` (the tool), `DockFiles` (what is in a folder), `DockView`, `DockCards`, `DockBarIcons`, `DockWindow`, `DockPane`.

One ordered list holds everything: apps, folders, Trash, widgets, spaces, lines and splits. Settings of the first version are taken over once.
- **Splits:** each begins a new piece of glass, as many as wanted. An empty piece stays visible with a plus, to drag something into. Anything can be
  dragged into any piece. Finder and the Trash can be moved but not removed. Running apps that aren't kept stay beside Finder.
- **Trash:** takes files, shows that it is full, puts the last ones back, and empties after a question. Finder does the emptying.
- **Folders:** sort by, display as folder or stack, view as automatic, fan, grid or list. Taken over from Apple's Dock, except the stack: it reads
  the folder all the time, so macOS would ask for permission before the user clicked anything.
- **Cards:** clock with month, battery, processor and memory, timer, keep awake, microphone. A click opens the first four; switches switch, and
  holding them opens the card. Escape or a click elsewhere closes it.
- **Dock, menu bar or both** for each app, folder, widget and the Trash.

How Apple's Dock is hidden:
- A switch of its own, off at first. Until then our Dock lies above Apple's.
- `autohide` and a very long `autohide-delay`, then Apple's Dock is started again. The values from before are saved first. Without that file
  nothing is hidden.
- A guard process gives them back when Snugbar ends in any other way than by quitting. Quitting and turning off do it at once.
- After a power cut they come back when Snugbar starts and the switch is off. ⌥⌘D always brings Apple's Dock back.

Measured with its real windows on 27.3.1: 0.08 % processor while visible, without the processor widget. It hides behind a window and comes back.

**Not tried yet:** hiding the real Dock of the Mac, badges while it is hidden, Stage Manager, full screen, a second screen.

**Windows** (`AppWindows`, `DockPreviews`): resting on a running app shows its windows; a click goes there, the cross closes one. Minimised windows lie
in front of the Trash. Apps tell us when one is minimised. Titles need the permission of the trackpad, pictures need Screen Recording.

Tried on 27.3.1: reading an app 20 to 50 ms, a picture about 120 ms. A window that Stage Manager put aside can't be pictured: the public way gives it
small and tilted, the private one empty. So the last good picture is remembered when the app is in front. With Stage Manager on,
minimising only puts a window aside, and it is never reported as minimised, so none can lie in the Dock then.
Minimised windows without Stage Manager are only tested with stand-ins. Windows on other spaces are not in the list.

**Sides and screens:** bottom, left or right, on the main or on every screen. `DockGeometry` in the core counts along and away from the edge, so
everything is written once. Each screen has a `DockPlace` with its own pointer and hiding; what lies in the Dock is the same everywhere.
At a side widgets are as wide as an icon, windows of an app lie below each other, and a fan becomes a grid.
Cards opened from the menu bar and the menu bar icons belong to the main screen.
Tested with two halves of one screen as two screens. **Not tried yet:** a real second screen.

**Files dropped on a folder** (`DroppedFiles`): moved on the same disk, copied from another one or with Option. The app they come from decides what is
allowed. Nothing is replaced: a taken name gets a number. What `SafePaths.allowsByHand` refuses is only copied, and folders of macOS not at all. A folder
or an app goes in when let go on the middle of the icon and beside it otherwise; an installed app always stays where it is. While dragging, the icon that
takes the files is framed and the label says what will happen. "Put Back" in the menu of the folder undoes the last move until Snugbar quits.
Copies are made in a place that macOS clears, then moved in. exFAT can't refuse to replace in one step, so there it looks first.

**More widgets:** next meeting, notes, last copies, network, free storage. None is there at first; the user adds them.
- The meeting widget reads the calendar once a minute while the Dock is visible, and nothing without the widget. It asks only from the button in its card.
- The note is one text in a file of its own (`DockNote`). It is saved half a second after the last key, when the card closes and at the end.
  A file that can't be read is never replaced.
- The Dock never shows what was copied, only the card does, while it is open.
- Network and storage come from Stats, which reads them anyway while the Dock shows one of its numbers.

## Why it comes last
Apple's Dock can't be replaced officially. All of these hide it with switches that Apple doesn't document (they exist on this
Mac) and draw their own. If ours stops, the user can't reach their apps. Badges, bouncing, minimised windows, Stacks, drag and
drop, and the Trash all have to be made again.

## Three stages, each useful alone
| Stage | What | Risk |
|---|---|---|
| A | **A bar of cards** beside or above Apple's Dock: the cards of tools 9 and 13 | Low |
| B | **Better Apple Dock:** window previews, click to minimise, scroll on an icon | Medium, Screen Recording |
| C | **Full replacement** with apps, cards, folders, several Docks | Very high |

Recommended: A, then B. C only if many users ask.

## What A contains
Cards: clock, next meeting, timer, now playing (if allowed), battery, processor and memory, network, keep awake, mic, notes,
shelf, last copies, Apple Shortcuts, a folder. Two sizes. Drag to order. Press and hold for the large view.
A trackpad layout can be shown as a card too.

## Settings
| Setting | Start value |
|---|---|
| Place | Above the Dock, or a screen edge |
| Show | Always, when the pointer is near, only on the desktop |
| Cards | Clock, timer, processor, keep awake |
| Size | Medium |
| Screens | Main |
| Previews (B) | Off |

## How it works
- A panel that follows the size and place of Apple's Dock. A card gets new values only while it is visible.
- B reads which Dock icon is under the pointer with the accessibility interface; previews with ScreenCaptureKit, only while
  shown, never stored.
- C: before hiding Apple's Dock, a small guard process starts. If Snugbar ends for any reason, the guard restores the
  Dock's old settings. Without this guard C may not ship.
- **Off:** panel gone, Dock settings exactly as before.

## Steps
A: panel, three cards, page, more cards. B: previews, clicks. C: own plan, own approval.

## Tests
Dock at all three sides, hidden, resized; screens added and removed; full screen; 10 minutes with the bar visible under 0.5 %.

## Hands-on check
- [ ] The bar never covers Apple's Dock or window buttons
- [ ] Works with a hidden Dock
- [ ] After Force Quit everything is as before

## Decision, 2026-12-25
Straight to the full replacement, like ZincWolf Dock.
