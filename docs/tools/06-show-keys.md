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
6. **Record to a file**, with or without showing the keys on screen.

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
| Record to a file | Off |
| Also show on screen while recording | On |
| File | Chosen by the user. Every recording is added to the same file |
| Record | Only shortcuts, or every key |

## Privacy: the strictest tool
This reads every key while it is on, so:
- Off by default, on only through a visible action, never after a restart.
- A red sign in the menu bar the whole time.
- Without recording, keys live only in memory until they leave the screen. No log, no list, no count, no network code nearby.
- macOS hides password fields from it, and we also stop showing while secure input is on, with a note "Password field".
- "Only shortcuts" is the start value, so typed text never appears by accident.

## Recording: extra rules
A file of keys can hold private messages and passwords typed into fields that aren't marked. The owner wants it, so:
- **Never hidden.** The red sign in the menu bar stays and can't be turned off, also when nothing is shown on screen.
- Starts only by hand in the app. Not by a rule, an imported layout or at login. Off after a restart, sleep or the chosen time.
- The first start says plainly what will be in the file, and asks.
- Nothing is written while secure input is on. The file gets "(password field)" instead.
- Plain text, one line for each time, added to the end of the same file. Readable only by the user's account.
- Buttons beside the setting: show the file, delete the file.
- Stops at 10 MB or when the disk is full, and says so.

## How it works
A listen-only event tap, so it can never block typing. A panel that ignores the mouse and does show in recordings.
**Off:** no tap, no panel.

## Steps
1. `KeyCaption` rules in the core: names, joining, counting. Reuse `KeyNames`. 2. Tap. 3. Panel. 4. Page. 5. Clicks and zones.
6. Recording.

## Tests
Joining and counting; other keyboard layouts; secure input stops output; nothing left after the time; a test that searches
the log for key names.

## Hands-on check
- [ ] Visible in a QuickTime recording
- [ ] Nothing shown while typing a password in Safari and in Terminal with `sudo`
- [ ] Off after restart
- [ ] Recording without showing: the red sign is there, the file has the shortcuts, no password
- [ ] A second recording is added below the first

## Decision
2026-12-24: wanted, with recording to a file as an option.

## State, 2026-12-25
Built: steps 1 to 6. The tap only listens. Keys that another program presses are ignored, because password managers type that way.
The trackpad button and the shortcut only show keys. Recording starts only from the page, and asks every time.
The user chooses a folder and the file is always `Snugbar keys.txt`, so another file is never written to.
Not built: choosing another screen than the main one.
Not tested by hand: everything in the list above.
