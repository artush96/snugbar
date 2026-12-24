# Tools: teardown and competitors

Checked 2026-12-24. `[OBSERVED]` was read on the maker's page or measured on the owner's Mac. `[REPORTED]` comes from another
site. `[INFERRED]` is our conclusion. Makers' own claims were not tested. Prices are what the page showed that day; "not found"
means the page did not show it.

## All-in-one rivals
| App | What it is | Good | Bad | Price |
|---|---|---|---|---|
| **Vorssaint** `[OBSERVED]` | About 66 tools, each can be installed or removed | Free, GPL-3.0, asks only for the permissions of chosen tools, Apple silicon | No figures for memory. Engadget calls the permissions a privacy trade-off. 1,500 open issues | Free |
| **ZincWolf** `[OBSERVED]` | Ten separate apps that share data | Polished, 17 notch tabs, 49 Dock widgets | Closed, one licence per Mac, crash reports on unless turned off | $19.99 each, Dock $24.99, all $119 (offer) |
| **Supercharge** `[REPORTED]` | Many small macOS changes | One maker with a good name | Not a replacement for this list | Not found |
| **CleanMyMac** `[OBSERVED]` | Cleaner, uninstaller, monitor, malware | Easy, guided | 423 MB on disk `[OBSERVED on this Mac]`, closed, subscription | $39.95 a year or $119.95 once `[REPORTED]` |

### Which of the sixteen does Vorssaint already have?
Has: keep awake with lid closed, mic mute, mirror, mouse scrolling, uninstaller, cleaner, stats, notch.
Does not have: mic and camera watch, show keys, background items, archives, folder rules, hiding menu bar icons, torrents,
Dock replacement, trackpad buttons. `[OBSERVED]`

## App by app
| App | Main job | Stand-out | Biggest complaint or limit | Price |
|---|---|---|---|---|
| Amphetamine | Keep the Mac awake | More than ten kinds of triggers | Lid closed on Apple silicon needs a separate script and password | Free |
| KeepingYouAwake | Same, simple | Wraps Apple's `caffeinate`, MIT | Not with the lid closed, by design | Free |
| MuteKey | Mute the mic with a key | Push to talk | Can't have toggle and push to talk together `[REPORTED]` | Free, tips |
| Mutify, Mic Drop | Same | AirPods stem, overlay | Paid | $9.99, $4.99 `[REPORTED]` |
| Micro Snitch | Shows mic and camera use | Log file, overlay | Doesn't say which app, as far as its page tells | Not found |
| OverSight | Same | Names the app, can block it, free | Can't always name it; needs an administrator account | Free |
| Hand Mirror | Look in the camera | Opens from the notch | Extras are paid; needs 14.4 in the owner's copy | Free, Plus once |
| Scroll Reverser | Reverse mouse only | Per device and per app, Apache | Only scrolling | Free |
| LinearMouse | Mouse settings | Per device, app and display; acceleration off, MIT | Page doesn't list limits | Free |
| Mac Mouse Fix | Trackpad gestures on a mouse | Smooth scrolling | No Magic Mouse, some Logitech buttons not seen | $2.99 |
| KeyCastr | Show pressed keys | Hides password fields, BSD | Lost window, permission trouble | Free |
| AppCleaner | Remove an app and its files | Drag and one click | Nothing beyond apps | Free |
| Pearcleaner | Same, more | Orphans, Homebrew, plug-ins, services | **Development stopped** in late 2025; watches only the Trash | Free, no commercial use |
| iStat Menus | Numbers in the menu bar | Sensors, fans, alerts, weather | Paid upgrades | Not found |
| Stats | Same | MIT, light | Sensors and Bluetooth cost the most energy; fan control not maintained | Free |
| LaunchControl | Background jobs | Finds faults, editor, log | Expert tool; can't change Apple's own | Not found |
| The Unarchiver | Open archives | Dozens of old formats | Last version March 2025; only unpacks | Free |
| Keka | Pack and unpack | Many formats | Licence not stated on its page | Free download |
| Hazel | Rules for folders | Text inside PDFs and images, revert, App Sweep | One-way sync only; stops at the first rule that fits | $42 |
| NotchNook | Hub in the notch | Meetings, files, AI agents | A user left because of high resource use `[REPORTED]` | €15 or €3 a month |
| ZincWolf Island | Same | Ready-made sets, 17 tabs | No list of permissions | $19.99 |
| boring.notch | Same | Free, GPL-3.0 | Not notarized, 291 open issues | Free |
| Ice | Hide menu bar icons | Most loved free one | **Doesn't work on macOS 27** | Free, GPL-3.0 |
| Thaw 3 | Same, for macOS 27 | Follow-up to Ice, version 3.0.2 on 2026-12-23 | macOS 27.4 already removes one of its two ways | Free, GPL-3.0 |
| Bartender 7 | Same | Works without Screen Recording | Beta problems with groups and iStat Menus | Paid |
| Transmission | Torrents | Small, can be controlled by other programs | Simple search and automation | Free |
| ZincWolf Dock | Replaces the Dock | Widgets, up to nine Docks | No trial | $24.99 |
| uBar | Same, or a taskbar | Previews, several screens | macOS 26 or later | $39 |
| DockDoor | Adds to Apple's Dock | Window previews, GPL-3.0 | Needs Screen Recording | Free |

## What was tested on this Mac
macOS 27.2.1, M2, MacBook with a notch (185 points wide, 33.5 high).

| Question | Result | Meaning |
|---|---|---|
| How is the menu bar drawn? | One window for the whole bar | The old way to hide icons is gone, as the reports say |
| Can another program move an icon? | 15 icons of 10 apps found, position can't be set on any | Moving needs Apple's own layout or a simulated ⌘-drag |
| How long does reading the icons take? | 2.1 s | Never on the main thread, never in a loop |
| Can the mic be muted? | The built-in one has a mute that can be set, without permission | Safe and simple |
| Can mic and camera use be seen? | Both can be read without permission; macOS lists the programs that use audio | Apps can be named for the mic. For the camera only on or off |
| Can sleep be stopped? | Yes, without permission | Lid closed is different and needs administrator rights |
| Does Apple's `bsdtar` open 7z and locked zip? | Yes. A locked 7z: no | Enough for most files without any added code |
| Can a bad archive write outside its folder? | No: `..`, a link and an absolute path were all stopped or kept inside | The tool is a good base |
| Does it keep the "downloaded" mark? | Yes | macOS still checks unpacked apps |
| Are the Dock's hidden switches there? | The four looked for exist | Hiding Apple's Dock is possible, but not official |

## The owner's `mac-cleaner` script
1,727 lines of Python. 15 groups: Trash, caches, logs, browsers, Electron apps, developer tools, package managers, project
builds, Docker, unused apps, leftovers, launch agents, Dock and login items, plug-ins, large files, backups, maintenance.

**Good, keep:** three risk levels, a list of protected folders, a check through links, dry run, a careful match of leftovers
(30 days untouched, vendor still installed, Apple names skipped).

**Must change in an app:**
- Caches and logs are deleted for good, and many are chosen from the start. In the app: Trash first, or a clear choice.
- Time Machine snapshots and saved window states are chosen from the start. In the app: never.
- "Free inactive memory" and "Rebuild Spotlight" don't make a Mac faster. Leave them out of the main list.
- One wrong match of a name can delete real data. The app shows why each file was matched.

**To add:** duplicates, a map of what fills the disk, a schedule that only reminds, app leftovers at the moment an app is
removed, an undo list.

## Not confirmed
- LaunchControl, Micro Snitch, Hand Mirror and iStat Menus prices were not on the pages we could read.
- Which kinds of signature macOS 27.3 accepts for the new permission: Apple's page doesn't say.
- How Thaw's "native" way works inside: to be read in its source before plan 14 starts.

## Sources
[Vorssaint](https://github.com/vorssaint/vorssaint-utils), [Engadget on Vorssaint](https://www.engadget.com/2319565/vorssaint-free-swiss-army-knife-macos-replace-utility-apps/),
[ZincWolf Island](https://zincwolf.app/island), [ZincWolf Dock](https://zincwolf.app/dock),
[Apple on the 27.3 permission](https://support.apple.com/en-us/149699), [Amphetamine](https://apps.apple.com/us/app/amphetamine/id937984704),
[KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake), [MuteKey](https://apps.apple.com/us/app/mutekey/id1509590766),
[Micro Snitch](https://www.obdev.at/products/microsnitch/index.html), [OverSight](https://objective-see.org/products/oversight.html),
[Hand Mirror](https://handmirror.app/), [Scroll Reverser](https://github.com/pilotmoon/Scroll-Reverser),
[LinearMouse](https://linearmouse.app), [Mac Mouse Fix](https://macmousefix.com), [KeyCastr](https://github.com/keycastr/keycastr),
[AppCleaner](https://freemacsoft.net/appcleaner/), [Pearcleaner](https://github.com/alienator88/Pearcleaner),
[CleanMyMac](https://macpaw.com/cleanmymac), [CleanMyMac review](https://nektony.com/reviews/cleanmymac-review),
[iStat Menus](https://bjango.com/mac/istatmenus/), [Stats](https://github.com/exelban/stats),
[LaunchControl](https://www.soma-zone.com/LaunchControl/), [The Unarchiver](https://theunarchiver.com/), [Keka](https://github.com/aonez/Keka),
[libarchive problems in 2026](https://ubuntu.com/security/notices/USN-8581-1), [unRAR licence](https://fedoraproject.org/wiki/Licensing/Unrar),
[Hazel manual](https://www.noodlesoft.com/manual/hazel/), [Hazel store](https://store.noodlesoft.com),
[NotchNook](https://lo.cafe/notchnook), [boring.notch](https://github.com/TheBoredTeam/boring.notch),
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), [Ice](https://github.com/jordanbaird/Ice),
[Thaw](https://github.com/thaw-app/Thaw), [macOS 27 menu bar thread](https://community.folivora.ai/t/macos-27-golden-gate-menu-bar-management-broken-solutions-ice-thaw-bartender-barbee-etc/47232),
[Bartender 7](https://www.macbartender.com/goldengate/releases/), [menu bar app compatibility](https://www.cleanbar.io/compatibility),
[Transmission](https://github.com/transmission/transmission), [uBar](https://ubarapp.com), [DockDoor](https://dockdoor.net),
[helper signing](https://developer.apple.com/forums/thread/799910).
