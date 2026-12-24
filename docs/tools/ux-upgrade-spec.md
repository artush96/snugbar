# Tools: UX spec

Everything here is `[PROPOSED]` until the owner approves it. The look stays that of the approved settings mockup: glass
sidebar, `Theme` colours, light and dark.

## Settings
```mermaid
flowchart LR
  S[Settings] --> P[Trackpad: Layouts, Pad, Gestures]
  S --> C[Clipboard history: 3 pages]
  S --> T[Tools]
  T --> A[All tools: list with switches]
  T --> E[One page for each tool that is ON]
  S --> G[App: General, Permissions]
```
- **All tools** lists the 16 in five groups, with a switch, one sentence, and what it needs ("Camera", "Password sometimes").
- The sidebar shows a page only for tools that are on. With everything off it stays as short as today.
- Pages of tools that are off can still be read from the list, so people see the settings before turning it on.
- Search finds settings of every tool, also of those that are off, and says "Off".
- **Permissions** is one page: which access is granted, which tool uses it, and which grant nothing uses any more.

| Group | Tools |
|---|---|
| Energy and sound | Keep awake, Mic mute, Mic and camera watch |
| Screen | Mirror, Show keys, Notch, Menu bar icons, Dock |
| Mouse | Mouse |
| Files and apps | Uninstaller, Cleaner, Archives, Folder rules, Torrents |
| This Mac | Stats, Background items |

## The same on every tool page
1. A live preview or the present state at the top.
2. The main switch, with the shortcut and "Add to a trackpad button" beside it.
3. Settings, most used first. Rare ones under "More".
4. A last line: what runs while this is on, and the memory it uses now. Measured, not promised.

## First start
Three ready-made sets, and "Choose myself". Nothing is on before the user chooses.

| Set | Tools |
|---|---|
| Everyday | Keep awake, Mirror, Mic mute, Uninstaller |
| Developer | Keep awake, Stats, Background items, Cleaner |
| Presenting | Keep awake, Mirror, Mic mute, Show keys |

## Menu bar
One ZonePad icon as today. Two-finger tap opens the menu, which gets a line for each tool with something to say: "Awake until
18:30", "Mic muted". Stats may add its own item, because its numbers must be visible.

## What gets better than today's apps
| Tool | Friction today | Our pattern | How we know it works |
|---|---|---|---|
| Keep awake | Dozens of trigger options in menus | One tap, then "for how long". Rules in plain sentences | On in one action |
| Mic mute | You can't tell if it is muted | Same sign in menu bar, notch and pad | State right within 0.2 s after another app changes it |
| Mic and camera watch | A dot, without history | Who used it, when, how long | Every use of 1 s or more is in the list |
| Mirror | Extra app and permission | Opens under the notch or icon, closes on click outside | Camera light off within 1 s |
| Mouse | Reversing one reverses both in macOS | One switch: "Mouse scrolls the other way" | Trackpad untouched in tests |
| Show keys | Forgotten and left on | Clear sign, turns itself off | No password field ever shown |
| Uninstaller | Only notices the Trash | Notices every way of deleting | Tests for Finder, Terminal, App Store, Homebrew |
| Cleaner | "87 GB of junk" fear | Says what each thing is and what deleting costs | Everything can be put back |
| Stats | Too many numbers | Three to start with | Under 0.5 % processor |
| Background items | Names nobody understands | App name and icon, "what is this" | Broken ones on top |
| Archives | Files spill into Downloads | Always one folder, then opens it | No file outside the folder |
| Folder rules | A wrong rule moves hundreds of files | Shows the result before turning on, undo per run | Undo brings all back |
| Notch | Everything at once | Empty until something happens | 0 % when closed and quiet |
| Menu bar icons | Breaks with updates | Uses Apple's own layout, says when something is impossible | Icons return when it is off |
| Torrents | Settings from 2005 | Paste or click a link, choose files, done | Nothing runs with no torrent |
| Dock | You lose Apple's Dock | Adds first, replaces only if asked | Apple's Dock back after a crash |

## New ideas that answer the complaints
1. **Trackpad buttons for tools.** Every tool offers actions to the pad.
2. **Proof of lightness.** Each page shows the measured cost of the tool, and "off" shows zero.
3. **One undo list.** Everything the Uninstaller, Cleaner and Folder rules moved, in one place, with "Put back".

## States every tool must show
Off, on and quiet, working, needs permission (with a button), can't work here (with the reason, such as "This Mac has no
notch"), failed (with "Try again").

## Shared look
`Theme` tokens only. Contrast 4.5 to 1 for text. Targets at least 28 points in settings and 44 points on glass surfaces.
Motion under 0.25 s, none with Reduce Motion. Solid colours with Reduce Transparency.
