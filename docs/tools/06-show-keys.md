# Tool 6: Show keys (like KeyCastr)

**Job:** viewers of my screen recording or lesson see which keys I press.

| | KeyCastr |
|---|---|
| For | Free, BSD, can show only shortcuts, mouse clicks, moves anywhere |
| Against | The window can get lost off screen; permission trouble; easy to leave on |

## What we build
1. Shows shortcuts only, or every key. Keys pressed one after another join, repeats are counted (⌘Z ×3).
2. Mouse clicks as a ring at the pointer.
3. The zone used on the pad, as an option. No other app can show that.
4. Place: one of six spots on a chosen screen, so it can't get lost.
5. Turns itself off after a time and when the Mac sleeps.

## Settings
| Setting | Start value |
|---|---|
| Show | Only shortcuts |
| Mouse clicks | Off |
| Trackpad zones | Off |
| Place, screen, size | Bottom middle, main, medium |
| Stays for | 1.5 seconds |
| Turn off after | 1 hour |
| Shortcut | None |

## Privacy: the strictest tool
This reads every key while it is on, so:
- Off by default, on only through a visible action, never after a restart.
- A red sign in the menu bar the whole time.
- Keys live only in memory until they leave the screen. No log, no file, no list, no count, no network code nearby.
- macOS hides password fields from it, and we also stop showing while secure input is on, with a note "Password field".
- "Only shortcuts" is the start value, so typed text never appears by accident.

## How it works
A listen-only event tap, so it can never block typing. A panel that ignores the mouse and does show in recordings.
**Off:** no tap, no panel.

## Steps
1. `KeyCaption` rules in the core: names, joining, counting. Reuse `KeyNames`. 2. Tap. 3. Panel. 4. Page. 5. Clicks and zones.

## Tests
Joining and counting; other keyboard layouts; secure input stops output; nothing left after the time; a test that searches
the log for key names.

## Hands-on check
- [ ] Visible in a QuickTime recording
- [ ] Nothing shown while typing a password in Safari and in Terminal with `sudo`
- [ ] Off after restart

## Decision
Is this wanted, although it puts key reading into the app? Without it, ZonePad can say "never reads what you type".
