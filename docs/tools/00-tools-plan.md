# Tools: one app instead of sixteen

Status: **approved on 2026-12-24.** The foundation and a first version of tools 1 to 13 and 16 are built. Each plan says what is still open.
Research: `teardown-and-competitors.md`.
Screens and settings: `ux-upgrade-spec.md`. Then one plan per app, `01` to `16`, in the recommended building order.

## The idea
Snugbar stays one menu bar app. Each app from the owner's list becomes a **tool** with its own switch, settings page and
plan. A tool that is off does no work: no timer, no event tap, no file watcher, no process, no permission question.

## Order
Small and safe first. Tools that share parts come after the part they need. Risky ones come last.

| # | Tool | Replaces | Size | Risk | Needs |
|---|---|---|---|---|---|
| 0 | Tools foundation (this file) | | M | Low | |
| 1 | [Keep awake](01-keep-awake.md) | Amphetamine | S | Low | |
| 2 | [Mic mute](02-mic-mute.md) | MuteKey | S | Low | |
| 3 | [Mic and camera watch](03-mic-camera-watch.md) | Micro Snitch | S | Low | |
| 4 | [Mirror](04-mirror.md) | Hand Mirror | S | Low | |
| 5 | [Mouse](05-mouse.md) | Scroll Reverser and others | M | Medium | |
| 6 | [Show keys](06-show-keys.md) | KeyCastr | S | Medium, privacy | |
| 7 | [Uninstaller](07-uninstaller.md) | AppCleaner | M | High, deletes files | |
| 8 | [Cleaner](08-cleaner.md) | CleanMyMac, `mac-cleaner` | L | High, deletes files | 7 |
| 9 | [Stats](09-stats.md) | iStat Menus | M | Low | |
| 10 | [Background items](10-background-items.md) | LaunchControl | M | Medium | |
| 11 | [Archives](11-archives.md) | The Unarchiver | M | Medium, untrusted files | |
| 12 | [Folder rules](12-folder-rules.md) | Hazel | L | High, moves files by itself | |
| 13 | [Notch](13-notch.md) | NotchNook, Island | L | Medium | 1 to 4, 9 |
| 14 | [Menu bar icons](14-menu-bar-icons.md) | Ice, Bartender | L | **Very high**, breaks with macOS updates | A trial first |
| 15 | [Torrents](15-torrents.md) | Transmission | L | High, network and a bundled program | |
| 16 | [Dock](16-dock.md) | ZincWolf Dock, uBar | XL | **Very high**, replaces a system part | 9, 13 |

One tool is finished and checked by the owner before the next one starts.

## What makes combining worth it
- **One permission instead of many.** Mouse, Show keys, Menu bar icons, Dock and the pad all use the same access.
- **Shared parts, built once:** leftover finder (7, 8, 10), safe deleting (7, 8, 12), cards (9, 13, 16), microphone and
  camera state (2, 3, 13), shortcuts (`HotKey`), app list (`AppCatalog`).
- **Trackpad buttons can drive every tool.** Mute, keep awake or open the mirror from a zone. No app in the research
  offers this. It is the reason to choose Snugbar and not another collection.

## What speaks against it
- **A strong free rival exists.** Vorssaint is GPL-3.0, has about 66 tools and about 40,000 GitHub stars. Eight of our
  sixteen are missing there: mic and camera watch, show keys, background items, archives, folder rules,
  menu bar icons, torrents, a full Dock replacement. So is the trackpad pad.
- **One crash stops everything.** A stuck event tap in one tool would hurt all of them.
- **Trust.** One app that can press keys, read keys, delete files and use the network looks alarming, even if every part
  is honest. Torrents and Show keys make this worse.
- **Upkeep.** Tools 14 and 16 can need repairs after any macOS update.
- **The name** ZonePad described only the trackpad part.

## How "off means off" works
```mermaid
flowchart LR
  S[Switch in Tools] --> H[ToolHost]
  H -->|on: creates| T[Tool object]
  H -->|off: stop, then releases| X[Nothing left]
  T --> L[Listeners: only while needed]
  T -->|long or risky work| J[Short job process, ends when done]
```
```swift
@MainActor protocol Tool: AnyObject {
    static var info: ToolInfo { get }          // id, name, symbol, permissions, default settings
    func start() throws                        // may be called again after stop
    func stop() async                          // releases every timer, tap, watcher, window and process
    var actions: [ToolAction] { get }          // offered to trackpad buttons and shortcuts
}
```
1. `ToolHost` creates a tool only when its switch is on. Off means `stop()` and then the object is released.
2. No tool code runs at launch for tools that are off. Their settings are only bytes in the settings file.
3. Listen to events. Poll only while a value is visible on screen.
4. Heavy work (cleaner scan, unpacking, torrents) runs in its own process, so its memory returns to macOS in full, and a
   crash there does not stop Snugbar.
5. A tool that fails to start shows the reason on its page. The others go on.

### Budgets
Measured on the owner's M2 Mac, macOS 27.2.1, 2026-12-24: the dev app uses 15 to 18 MB of resident memory. An empty AppKit
program uses 5.4 MB. Reading processor and memory load costs 0.008 ms. The rest are targets, to be measured per tool.

| State | Memory | Processor |
|---|---|---|
| Tool off | No measurable difference | 0 wake-ups |
| All small tools on, nothing happening | At most 15 MB more | Under 0.1 % |
| Stats in the menu bar, every 2 s | At most 10 MB more | Under 0.5 % |
| Cleaner scan | Its own process, at most 200 MB, gone after | One scan at a time, low priority |

**Test for every tool:** turn it on and off 100 times. Memory, threads, event taps, windows and child processes must
return to the starting values. This test blocks "done".

## Permissions
| Access | Tools | When it is asked |
|---|---|---|
| Control this Mac (Accessibility; from 27.3 System & App Protection Override) | 5, 6, 14, 16, and the pad | Already granted for the pad |
| Camera | 4 | First time the mirror opens |
| Microphone | None. Muting and watching don't record | |
| Full Disk Access | 7, 8 for protected folders | A button on the page. Both work without it, and say what they can't see |
| Screen Recording | 16, only for window previews | A button |
| Calendar | 13, only for the next meeting | A button |
| Administrator password | 1 (lid closed), 7, 8, 10 for system files | Each time, by macOS itself |

- Apple says about the override that such an app can see every window and capture every keystroke. Our page must say plainly
  what we do with it.
- **No permanent administrator helper.** Apple's engineers say a helper and its app need the same Apple-issued signature,
  which our ad hoc downloads don't have. Asking for the password per action is also safer.

## Signing: needed before most tools
**Decided: Developer ID and notarization.** Why: today's downloads are signed ad hoc. macOS ties a permission to the signature, and an ad hoc signature changes with every
version. Users would have to grant access again after **every update**. This is annoying with one permission and
unacceptable with six. Apple Developer Program membership ($99 a year) fixes it and also removes the warning at first
launch. The dev build is not affected: it uses the owner's own certificate.

## Licences: what may be reused
Snugbar is GPL-3.0. The owner decided to write everything from scratch, so this table is only kept for reference. The one
exception would be the Transmission engine as a separate program.

| May be used, with its notice | May not be used |
|---|---|
| Vorssaint, Ice, Thaw, boring.notch, DockDoor (GPL-3.0) | Pearcleaner (Commons Clause) |
| LinearMouse, Stats, KeepingYouAwake (MIT) | Mac Mouse Fix 3 (its own licence) |
| KeyCastr, mediaremote-adapter (BSD) | unRAR code (not compatible with the GPL) |
| Scroll Reverser (Apache 2.0) | Any closed app: only ideas, never code, icons or text |
| Transmission (GPL-2.0 or GPL-3.0) | |

**Warning about selling:** once code from another GPL project is inside, the owner can no longer offer Snugbar under a
different licence. Selling it stays allowed, but the source must stay open. Thaw also has an exception file to read first.

## Rules in CLAUDE.md that would change
| Rule today | Change | For |
|---|---|---|
| The event tap is on only during a hold and similar | The Mouse tool gets its own tap, on only while a mouse is connected | 5 |
| Never store key codes | One exception: the file of Show keys, only while the user records | 6 |
| No third-party dependencies | One exception: the Transmission engine as a separate program | 15 |
| No script action | Stays, also in folder rules | 12 |
| New | Only `RemovedFiles` removes user files, always to the Trash | 7, 8, 10, 12 |

## Foundation: state, 2026-12-24
Built: steps 1 to 4 and 6. `ToolHost` creates and releases tools. The page All tools has the switches. The pad and the
clipboard history are in that list with their own switches, but `ToolHost` doesn't run them (step 5 stays open).
The `Tool` protocol is smaller than the sketch above: details are added when a second tool needs them.
The page shows no memory number per tool, because macOS counts memory only for the whole app.

## Foundation: steps
1. `Tool`, `ToolInfo`, `ToolHost` in the app; pure rules in `SnugbarCore`. Settings: one section per tool with defaults.
2. The Tools page: list, search, switches, what each one needs (`ux-upgrade-spec.md`).
3. "Run a tool action" as a new zone action, and shortcuts per tool.
4. The 100 times on and off test, as a reusable helper.
5. Move the pad and the clipboard behind the same switches, without changing how they work.
6. Hands-on check with one very small tool: Keep awake.

## Decisions of the owner, 2026-12-24
1. The order stays. Tools 1 to 13, then the trial for 14, then a decision about 15 and 16.
   2026-12-25: the trial for 14 passed and the tool waits. 16 comes before 15.
2. The owner is a member of the Apple Developer Program. Downloads will be signed with a Developer ID and notarized. Still
   missing on the owner's Mac: the "Developer ID Application" certificate.
3. Everything is written from scratch. Other projects are read for ideas and known problems, their code isn't copied. So the
   owner keeps every licence choice.
4. Show keys is wanted, also with recording to a file (`06-show-keys.md`).
5. The new name is Snugbar. The app is renamed before the first release.
6. The clipboard audit came first. The first release waits: the owner chose to build the tools before it.
7. GitHub only, open source, no App Store.

## Menu bar and windows, 2026-12-25
- The Snugbar icon no longer changes when the microphone is muted. Mic mute has its own icon, only while muted.
- Each tool is in the menu of Snugbar, or has an icon of its own (`AppSettings.ownIcons`, `ToolIcons`). The user chooses on the page All tools.
- The clipboard history opens at the same place from the icon and from the keyboard.
- Mic and camera watch has a window with the whole history by day.
- Windows come up with `bringUp`: the plain `activate()` is refused to an app without a Dock icon, and the window stayed below.
- Waiting for approval: tools in the place of the clipboard history, as apps or as a list, and one window for each tool.

## Stage Manager, 2026-12-25
Checked on macOS 27.3.1: a window of an app without a Dock icon gets no place at the side in Stage Manager. Behind another app it is lost.
As an ordinary app the same window goes to the side. So `StagePresence` makes Snugbar an ordinary app while one of its windows is open, only when
Stage Manager is on. The Dock icon goes with the last window.

## The list of tools and their windows
Built on 2026-12-25 from the approved mockup. The history window has a button left of the settings button. It puts the tools that are on in
the place of the clipboard list, as apps or as a list (`toolLook`, remembered). Arrows, Return, Tab (apps or list) and Escape (back) work.
Opening the history always starts with the clipboard. A tool opens in a window of its own (`ToolWindows`), with a button to its settings.
Mirror opens the mirror itself, and Mouse has only settings. "Turn tools on or off" opens the page with all switches. While the tools are
shown, the settings button does the same. Settings pages and windows share their lists (`CleanerResults`, `BackgroundList`).
Recording keys still starts only on its settings page.
