# Clipboard history: UX spec

Everything here is `[PROPOSED]` until the owner approves it. Evidence is in `teardown-and-competitors.md`, the steps in
`../05-clipboard-history.md`.

## Screens
```mermaid
flowchart LR
  K[Double ⌘ or a shortcut] --> P[History panel]
  I[Click the menu bar icon] --> P
  R[Two-finger tap the icon] --> M[Menu: Pause, Trackpad pad, Settings, Quit]
  P -->|gear beside search| S[Settings]
  P -->|Return| A[Pasted in the app in front]
  P -->|⌘K| X[Actions for the item]
  M --> S
  S --> C[Clipboard tab]
```
- **Panel:** search field on top, with the type filter and the gear at its right. Rows below: icon or thumbnail, text,
  app and time. A preview beside the list. It opens in the upper middle of the screen in use, or under the icon when
  the icon was clicked.
- **Menu:** Pause saving, Skip next copy, Trackpad pad on or off, Settings, Quit. It replaces today's menu window; the
  pad's problems and permission button move to the panel's bottom line and to Settings.
- **Settings:** the present Layouts and General tabs, plus **Clipboard**.

## Keys
| Key | Does |
|---|---|
| Type | Searches at once |
| ↑ ↓ | Moves |
| Return | Pastes. ⌘Return only copies. ⇧Return pastes plain text |
| ⌘1 to ⌘9 | Pastes that row |
| ⌘P | Pins or unpins |
| ⌘⌫, then ⌘Z | Deletes, then brings it back |
| Tab | Next type filter |
| ⌘Y | Shows or hides the preview |
| ⌘K | All actions |
| Esc | Clears the search, then closes |

## What gets better
| Feature | Friction today | Our pattern | How we know it works |
|---|---|---|---|
| Open | Three-key shortcuts are easy to forget | Double ⌘, with a normal shortcut as a second way | Opens in under 100 ms |
| Unlimited history | Maccy slows down or stops at a limit | Only visible rows are loaded, search runs in the database | Under 50 ms per letter with 100,000 items |
| Memory | Grows for days | Pictures stay on disk, a small capped thumbnail cache | Under 120 MB after a 24 hour run |
| Screenshots | Choose a file or the clipboard | Both: the file stays and the picture is ready to paste | First row and on the clipboard within 1 s of the file being saved |
| Videos and files | Only a path, dead once the file moves | A copy is kept. On the same disk macOS shares the space with the original | A deleted original still pastes |
| Paste | A choice hidden behind Option | Return pastes; one setting swaps it | Three keys from any app: ⌘⌘ Return |
| Secrets | Each app must be found and added | Marked copies are never saved, password apps are excluded from the start | Tests with marked copies |
| Delete | A confirmation, or gone for good | Deletes at once, with undo | No dialog for one item |
| Pins | Take over the list | A folded Pinned section with names | Recent copies stay visible |
| Pause | A hidden modifier click | A menu item, and the icon changes | State is visible without opening anything |

## States
| State | The panel shows |
|---|---|
| No history yet | "Copy something and it appears here" and the open shortcut |
| Nothing found | The search words, and a button to clear the filter when one is on |
| Loading a large picture | The row at once, the picture when ready |
| Paused | A line with a Resume button |
| No permission to paste | Return copies instead and says so, with Allow access |
| macOS asks before reading the clipboard | What to choose in System Settings, with a button that opens it |
| Original file is gone and no copy was kept | The row stays, marked "File is gone" |
| Disk full or history can't be saved | A line that says so. Copies still work normally |
| History file damaged | It is kept aside and a new one starts, as layouts do today |

## Look
Uses `Theme` as it is: the panel is `pad`, rows are clear, the chosen row is `zoneRaised`, and lime marks one thing
only, the pinned or active state. Text contrast at least 4.5 to 1. Rows are 44 pt high, the search text 22 pt, the
radius 28. The panel fades in 0.12 s, or appears at once with Reduce Motion. All rows and keys work with VoiceOver.

## Three things others don't have
1. **Clips on the trackpad.** Hold Right ⌘ and the last copies are the buttons. Lift on one to paste it. Only ZonePad
   can do this.
2. **A history without a limit that stays quick**, the oldest open wish for Maccy.
3. **Screenshots that are a file and a copy at the same time.**

## Technical blueprint
- Swift and SwiftUI in an `NSPanel` that takes keys without activating ZonePad, so the other app keeps its cursor.
- `NSStatusItem` replaces `MenuBarExtra`, which can't tell a click from a two-finger tap.
- macOS's own SQLite with full text search. No third-party package.
- `ZonePadCore` holds the rules without AppKit: double tap, what to ignore, limits, sorting, search words. The app holds
  `ClipboardWatcher`, `ClipboardStore`, `ScreenshotWatcher`, `Paster` and the views.
- Pictures and files lie beside the database, named by their hash, readable only by the user.
- No server, account or sync.

## Deliberately not included
| Idea | Why |
|---|---|
| Sync | Needs a paid Apple account and sends private data away |
| Link previews | ZonePad promises never to use the internet |
| AI actions | Same reason |
| Encrypting the history | Search would need a third-party database. FileVault protects the disk, and we say so plainly |
