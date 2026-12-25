# Tool 14: Menu bar icons (like Ice, Bartender)

**Job:** too many icons, some lost behind the notch. Hide the ones I don't need, find them when I do.

## Why this is the riskiest small tool
- Until macOS 26 every icon was a window that could be moved off the screen. **macOS 27 draws one window for all of them.**
  Confirmed on this Mac. Ice no longer works, Bartender and others had to be rebuilt.
- The position of an icon can't be set from outside: tried, 0 of 15.
- Thaw 3 found two ways. One of them is already gone in macOS 27.4. Its last fixes came out on 2026-12-23.
- macOS 27 now has a button of its own for icons that don't fit, and switches under System Settings, Menu Bar.

| | For | Against |
|---|---|---|
| Thaw 3 | Free, GPL-3.0, works on 27, follows Apple's layout | New bugs every few days |
| Bartender 7 | Long experience | Paid, groups missing in the beta |
| macOS 27 itself | Can't break | Can't choose what is hidden in the overflow |

## First a trial, not a tool
Read Thaw's source and its licence exception. Build a throwaway program that hides and shows one icon through Apple's own
layout. **Go on only if** it works on 27.2 and the 27.3 or 27.4 beta, the icons come back when it is killed, and it needs no
simulated mouse. Otherwise stop, and tell users that Thaw exists.

## The trial, 2026-12-25
Read: the documents and some source of Thaw, and what two smaller open projects write about themselves. No code was taken. This Mac has 27.3.1.

| Way to hide | State |
|---|---|
| Ask the menu bar process of macOS to hide items ("Full" in Thaw) | **Gone in 27.4**, which refuses it. Thaw's part for it is closed source |
| The switch per app in System Settings, Menu Bar ("Native") | Used on 27.2 to 27.4. The only way left |

What the second way means:
- The switches are one value, `trackedApplications`, in the protected file of Control Center. **The user has to pick that file once.** Without
  that it can't be read: checked here.
- The switch is per app, not per icon. The clock, Control Center and other icons of Apple have none.
- **A switch stays off after a crash.** Icons come back only if something gives them back: a helper that outlives the app, the next start, or the
  user in System Settings.
- A hidden icon must be shown again before its menu can open. On the 27.4 beta Thaw has open bugs with exactly that.
- Finding and pressing icons needs the access for the whole Mac. From 27.3 it is called System & App Protection Override.

A throwaway program, not in this repository, hides and shows an icon of its own three times, then ends itself by force while a helper gives the icon
back. Its rule that only its own switch may change is checked with invented data. **Result on 27.3.1, run by the owner:** the star went away and came back in all three rounds. After the forced end the helper
wrote the switch back within 0.1 s, and the star reported itself visible 0.6 s after the end. The access to the file also worked in the helper.
Only an icon made for the trial was tested, no icon of another app and no menu of a hidden icon.

| Go on only if | So far |
|---|---|
| Works on 27.3 | **Yes**, on 27.3.1 |
| Works on 27.2 and 27.4 | Only what others report. No such Mac here |
| Icons return when it is killed | **Yes**, with a helper. Not after a power cut: then at the next start |
| No simulated mouse | True for hiding. Not for changing the order |

## What we would build
1. Two groups: shown and hidden. A page to drag icons between them.
2. **A second row:** hidden icons in a strip below the menu bar, by click, shortcut or trackpad button. A click there opens the
   real menu.
3. Search: type an app name, press Return, its menu opens.
4. Shown for a while when an icon changes.
5. Order, if Apple's layout allows it.

macOS 27 only at first. Older systems need the old way, which would be a second tool to maintain.

## Settings
| Setting | Start value |
|---|---|
| Shown, hidden | All shown |
| Open the strip by | Click on the Snugbar icon with ⌥, shortcut |
| Close it after | 10 seconds |
| Icons that can't be hidden | Listed with the reason |

## How it works
Icons are found with the accessibility interface. That took 2.1 seconds here, so it runs in the background, on app start
and quit, never in a loop. Pictures of the icons would need Screen Recording; app icons are used instead.
**Off, quit or crash:** the layout from before is restored. It is saved before the first change.

## Known limits, from the others
The clock, Control Center and the camera sign can't be hidden. An app with several icons may only hide all of them.

## Hands-on check
- [ ] Every icon returns after off, quit, and Force Quit
- [ ] A click in the strip opens the right menu
- [ ] Notification Center still opens from the clock
- [ ] Screen with a notch and one without

## Decision
Open, for the owner. Recommended: a **small version**. Choose which apps to hide, one click shows all of them for some seconds, and a helper gives
them back. No second row, no search, no order. Off, quit and crash give back only what Snugbar turned off.
