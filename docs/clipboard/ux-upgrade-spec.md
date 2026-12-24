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
- **Panel:** search field on top with the settings button at its right. Below, the rows: icon or thumbnail,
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
| ⌘P | Pins or unpins. ⌘N names a pinned copy |
| ⇧↑ ⇧↓, ⌘click, ⇧click | Chooses several, pasted in that order |
| ⌘O, or the button in the row | Opens a link, picture or file in its default app. ⌘R shows a file in Finder |
| ⌥↑ ⌥↓, or drag | Changes the order of the pins |
| ⌘T | Copies the text in an image |
| ⌘⌫, then ⌘Z | Deletes, then brings it back |
| ← →, or Tab | Changes the type filter |
| ⌘K | All actions |
| Esc | Clears the search, then closes |

## What gets better
| Feature | Friction today | Our pattern | How we know it works |
|---|---|---|---|
| Open | Three-key shortcuts are easy to forget | Double ⌘, with a normal shortcut as a second way | Opens in under 100 ms |
| Unlimited history | Maccy slows down or stops at a limit | Only visible rows are loaded, search runs in the database | Under 50 ms per letter with 100,000 items |
| Memory | Grows for days | Pictures stay on disk, a small capped thumbnail cache | Under 120 MB after a 24 hour run |
| Screenshots | Choose a file or the clipboard | Both: the file stays and the picture is ready to paste | First row and on the clipboard within 1 s of the file being saved |
| Videos and files | Managers can fill the disk with copies | Only a link is saved, and the file is pasted from where it is | Copying a file adds no file to the history folder |
| Paste | A choice hidden behind Option | Return pastes; one setting swaps it | Three keys from any app: ⌘⌘ Return |
| Secrets | Each app must be found and added | Marked copies are never saved, password apps are excluded from the start | Tests with marked copies |
| Delete | A confirmation, or gone for good | Deletes at once, with undo | No dialog for one item |
| Pins | Hard to find among many copies | Always on top in the user's order, with names and their own filter | Recent copies stay visible |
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
| The file was moved or deleted | The row stays, and says so when it is used |
| Disk full or history can't be saved | A line that says so. Copies still work normally |
| History file damaged | It is kept aside and a new one starts, as layouts do today |

## Look
The owner asked on 2026-12-24 for a design closer to Spotlight, in Apple's Liquid Glass.
- **Two pieces of glass, then the results.** A floating search capsule with a round settings button at its right, and
  below them one glass panel with the list. The owner chose the compact version, without a preview.
- **Real system glass:** `glassEffect` in one `GlassEffectContainer`, from macOS 26. On macOS 14 and 15 the same shapes
  use the system's blurred material.
- **Glass is only for the outer pieces.** Rows are plain fills on it, never glass on glass.
- **Sizes:** capsule 64 pt high with 24 pt text, panel radius 32, rows 48 pt with radius 24, controls 44 pt capsules.
- **Colour:** follows light or dark mode. Lime marks only Paste, the main action. Switches use the system accent.
- **Contrast:** text at least 4.5 to 1 on bright and dark wallpapers. Reduce Transparency gives solid panels, and
  Increase Contrast gives clear borders.
- **Motion:** the panel grows out of the capsule in about 0.2 s. With Reduce Motion it appears at once.
- **Settings:** a floating sidebar and rounded groups. The trackpad pad keeps its own dark look.
- New sizes and colours go into `Theme`. All rows and keys work with VoiceOver.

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
