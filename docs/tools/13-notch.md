# Tool 13: Notch (like NotchNook, ZincWolf Island)

**Job:** the dead space around the camera shows what matters now, and holds things for a moment.

| | For | Against |
|---|---|---|
| NotchNook | Meetings, files, AI agents | A user reports high resource use; best parts in Pro |
| ZincWolf Island | 17 tabs, ready-made sets | Closed; no list of permissions |
| boring.notch | Free, GPL-3.0, active | Not notarized, many open issues |
| Vorssaint | Same idea, free, part of a set | One of 66 things |

## State, 2026-12-25
A first version is built: steps 1 to 7. Files: `NotchRules` in the core, `Notch` (the tool and its panels), `Meetings`, `NotchView`.
- The open notch is a second panel below the menu bar, so it covers no icon.
- Signs are left of the notch, in a panel that lets every click through. macOS 27 doesn't tell apps where the menu bar icons are, so a very long menu
  of an app can lie under them.
- The closed notch has no timer. Pointer and dragged files wake it.

Open: step 8 waits for the owner's yes. Not measured yet: 10 minutes closed. Not tried yet: a second screen, full screen.

## What we build, one card at a time
| Step | Card | From |
|---|---|---|
| 1 | Shape, open and close, settings | New |
| 2 | Shelf: drop files, drag them out, AirDrop | New, files as links like the clipboard |
| 3 | Last copies | Clipboard history |
| 4 | Keep awake, Mic mute, Mirror | Tools 1, 2, 4 |
| 5 | Timer | New |
| 6 | Stats | Tool 9 |
| 7 | Next meeting, with a join button | Calendar permission |
| 8 | Now playing | See below |

Beside the closed notch, only while it is true: timer, muted, awake, charging, recording.
Left out: terminal, AI usage, lyrics (they'd send song titles to a server), replacing the volume display.

## Settings
| Setting | Start value |
|---|---|
| Opens by | Pointer rests 0.2 s, or click |
| Cards and order | Shelf, copies, timer |
| Signs beside the notch | All on, one switch each |
| Screens | The one with the notch. Others: a small pill, off |
| Hide in full screen | On |
| Hide in screenshots | Off |
| Empty the shelf after | 1 day |

## How it works
- Size from macOS: here 185 × 33.5 points. A panel above the menu bar that lets clicks through outside its shape and doesn't
  take the keyboard until something is typed.
- Closed and quiet means nothing is drawn: no animation, no timer. A small tracking area waits for the pointer.
- A card is built when it opens and released when it closes.
- Now playing: since macOS 15.4 apps can't read it. A known way runs Apple's own Perl to reach it. It can break at any
  time, and it would break our rule that only times are read, never titles. So this card is last and needs its own yes.
- The menu bar sits on the same spot: open below it, never cover icons. **Off:** no panel.

## Steps
As in the table. Each card is its own slice with its own check.

## Tests
Shape for every screen size; screen connected and removed; full screen; several Spaces. 10 minutes closed: 0 % processor.

## Hands-on check
- [ ] Opens without delay, never by accident when going to the menu bar
- [ ] Dragging a file to the notch and out to Mail
- [ ] Works with a second screen and the lid closed

## Decision
Now playing with song titles: yes or no? It is the most used card in rival apps.
