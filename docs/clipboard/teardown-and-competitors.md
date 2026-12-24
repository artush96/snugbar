# Clipboard history: teardown and competitors

Researched on 2026-12-24. Tags: `[OBSERVED]` was read in public docs or source, or measured on the owner's Mac (macOS
27.2.1, arm64). `[INFERRED]` is a conclusion. `[PROPOSED]` is our own idea. Only capabilities are studied. No branding,
text or code is copied.

## The job
Find something I copied before and put it where I am typing, without leaving the keyboard or losing my place.

| Person | Needs |
|---|---|
| Developer | Many small texts a day, plain paste, no passwords saved |
| Writer or support | The same answers again and again, so pins with names |
| Designer | Images, screenshots, colours, short videos |

ZonePad stays free and open source, so there is no payment model. People stay if it is fast and never loses a copy.

## Comparison
| App | Core value | Standout | Biggest complaint or limit | Price |
|---|---|---|---|---|
| [Maccy](https://github.com/p0deje/Maccy) 2.8.0 | Light, keyboard first | Simple list, text in images | No unlimited history ([#310](https://github.com/p0deje/Maccy/issues/310)) and memory growth ([#384](https://github.com/p0deje/Maccy/issues/384), [#1240](https://github.com/p0deje/Maccy/issues/1240)) `[OBSERVED]` | Free, MIT |
| [Raycast](https://manual.raycast.com/clipboard-history) | History inside a launcher | Type filter, action menu, delete by time | Unlimited history needs Pro. A whole launcher for one job `[INFERRED]` | Free for 3 months of history |
| [Paste](https://apps.apple.com/app/paste-clipboard-manager/id967805235) | Visual cards, sync | Pinboards, paste several in order | Subscription or a high one-time price `[INFERRED]` | $29.99 a year, $89.99 once `[OBSERVED]` |
| [Pesty](https://github.com/momenbasel/pesty) | Open source take on cards | Colour per app, type chips | Young project `[INFERRED]` | Free, MIT |
| Spotlight, macOS 26 and later | Built in | Nothing to install | Keeps 30 minutes, 8 hours or 7 days ([guide](https://snug.so/blog/how-to-see-clipboard-history-on-mac)). Sources disagree about images | Free |

More on complaints:
- Maccy 2.8.0 fixed one memory leak and a user reports 50 to 100 MB after it. Another still reports growth on 2.8.0
  after 16 days. On the owner's Mac it used 92 MB. `[OBSERVED]`
- The Maccy maintainer says the whole window gets slow with a very large history, not only search. `[OBSERVED]`
- Screenshots saved as files don't reach the clipboard ([#808](https://github.com/p0deje/Maccy/issues/808)). `[OBSERVED]`
- A restored image can paste the file's current content instead of the copied one
  ([#1676](https://github.com/p0deje/Maccy/issues/1676)). `[OBSERVED]`
- Fake Maccy sites spread malware, so our README must name the one real download page. `[OBSERVED]`
- No Reddit complaints were found by search, so this list leans on GitHub issues.

## What every app can do
| Feature | Trigger | Result and edge cases | Seen in | Tag |
|---|---|---|---|---|
| Capture | Anything is copied | One item with all its formats. The same copy again moves to the top. Empty text is skipped | All | OBSERVED |
| Ignore secrets | A copy marked concealed, transient or auto-generated ([rules](http://nspasteboard.org)) | Never saved | Maccy, Pesty | OBSERVED |
| Ignore apps, types, patterns | Settings | Not saved. Maccy can also save only from listed apps | Maccy, Raycast (apps) | OBSERVED |
| Pause, or skip the next copy | Click with a modifier | The icon shows it | Maccy | OBSERVED |
| Open | Shortcut or menu bar icon | A window over the current app, which keeps its cursor | All | OBSERVED |
| Search | Type | Exact, fuzzy or pattern search. Empty state when nothing matches | Maccy | OBSERVED |
| Filter by type | A shortcut or chips | Text, images, files, links, colours | Raycast, Pesty | OBSERVED |
| Paste, copy only, paste plain | Return with modifiers, ⌘1 to ⌘9 | Goes to the app in front. Needs permission; without it, copy only | All | OBSERVED |
| Preview | A key, or by itself after a delay | Full text or picture, size, app and time | Maccy, Raycast | OBSERVED |
| Pin | A shortcut | Stays on top and is never removed by limits | Maccy, Raycast | OBSERVED |
| Rename, edit | Action menu | Easier to find; quick fixes before pasting | Raycast, Maccy (pins) | OBSERVED |
| Text in images | In the background | Pictures are found by their words | Maccy, Raycast | OBSERVED |
| Paste several | Select more than one | Pasted in order | Maccy, Paste, Pesty | OBSERVED |
| Delete, delete by time, clear | Keys | Pins stay unless the user says so | Maccy, Raycast | OBSERVED |
| Limits | Settings | By count in Maccy (default 200), by time in Raycast | Maccy, Raycast | OBSERVED |
| Link previews | Automatic | Needs the internet | Raycast | OBSERVED |
| Sync | Account or iCloud | Same history on all devices | Paste, Pesty | OBSERVED |

## Data, as we would keep it `[PROPOSED]`
```mermaid
erDiagram
  ITEM ||--|{ PART : "has formats"
  ITEM ||--|| SEARCH : "is found by"
  ITEM { int id string kind string title string text string hash string source_app date last_copied int copies date pinned_at string name int size }
  PART { int item_id string type blob data string file }
  SEARCH { string text string name string image_text }
```
Checks: `hash` is unique, so there are no doubles. A part has data or a file, never both. Sizes and text lengths have
hard limits. A file without an item is deleted.

## Measured on the owner's Mac `[OBSERVED]`
| Question | Result | Meaning |
|---|---|---|
| Can another app read the clipboard without a prompt? | `accessBehavior` is "always" for a test app with its own identity | Works today. Apple built the prompt already, so the "ask" state must be handled |
| What does one check for a new copy cost? | 1.7 µs | Checking 4 times a second is free |
| Search in 100,000 texts (SQLite full text) | 3 ms for a rare word, 86 MB on disk | Unlimited history can stay fast |
| Find text in one screenshot | 0.3 s, but 42 s the very first time | Must run in the background at low priority |
| Are screenshots marked? | Yes, `kMDItemIsScreenCapture` on the file | Real screenshots can be told from other pictures |
| Is Siri on? | Yes. Its double ⌘ setting could not be read | Double ⌘ may open Siri too. See the plan |
