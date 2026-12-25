# Tool 7: Uninstaller (like AppCleaner)

**Job:** when an app goes, its files go too, however I delete it.

| | AppCleaner | Pearcleaner | Hazel App Sweep |
|---|---|---|---|
| For | Drag, one click | Orphans, Homebrew, helper that watches the Trash | "Put Back" also returns the files |
| Against | Little control | Development stopped, only the Trash is watched, some files missed | Part of a $42 app |

## What we build
1. **Notice every way of deleting**, then offer the related files:

| Deleted by | How it is seen |
|---|---|
| Moved to the Trash in Finder | App folder change; the app is now in the Trash |
| `rm -rf` in Terminal | App folder change; the app is gone everywhere |
| Apps view (App Store apps) | App folder change |
| `brew uninstall` | App folder change; Homebrew's own leftovers are added |
| The maker's uninstaller | App folder change |

2. Remove from our side: drag an app in, choose from a list with size and last use, or right-click.
3. A list of files with the reason for each match, and three levels: surely, probably, shared with another app. Only "surely" is
   chosen.
4. Quits the app first, removes its login item and background items.
5. Orphans: files of apps that went long ago.
6. Put back everything.

## The important trick
After `rm` there is no app left to ask for its name. So a small index of installed apps (path, bundle ID, name, team, group
folders) is kept in advance and updated on each change. Without it, only the Trash case can work. This index is app names in a
file: only on this Mac, removed with the tool.

## Not fooled by
- **Updates**, which delete and add the app in seconds: wait 60 seconds, then look for the same bundle ID in both app folders and
  through Launch Services.
- Moving an app to another folder or disk; an external disk that was ejected; a second copy; renaming.
- Apps of the same maker that share a folder (Adobe, Google, JetBrains): shown as shared, not chosen.

## Where it looks
Application Support, Caches, Containers, Group Containers, Preferences, Saved Application State, HTTPStorages, WebKit, Logs,
Cookies, Application Scripts, LaunchAgents, LaunchDaemons, PrivilegedHelperTools, plug-in folders, package receipts,
Homebrew. Rules start from `mac-cleaner`: vendor check, protected folders, check through links.

## Settings
| Setting | Start value |
|---|---|
| Notice deleted apps | On |
| Then | Ask me. Never by itself |
| Watched folders | Applications, Applications in the home folder |
| Never touch | List of apps and folders |
| Also search system folders (password) | Ask each time |

## How it works
FSEvents on the app folders: no polling, macOS wakes us. `LeftoverFinder` and `SafeDelete` are shared with tools 8 and 12.
`SafeDelete` moves to the Trash, refuses protected folders, checks again just before moving, and writes an undo entry.
Protected containers need Full Disk Access; without it the list says what couldn't be read. Files owned by the system: macOS
asks for the password. **Off:** watcher stopped, index deleted.

## Steps
1. `LeftoverRules` in the core with many invented names. 2. `SafeDelete` with undo. 3. List and window, removing from our side.
4. Index and watcher. 5. Each way of deleting. 6. Orphans.

## Tests
Only on invented apps in a temporary folder, never on real ones. Two apps where one name contains the other; shared vendor;
update inside 60 s; link to a protected folder; file changed after the scan; undo after a partial failure.

## Hands-on check
- [ ] A throwaway app removed by Finder, Terminal, Apps view and Homebrew: each time one offer
- [ ] Updating an app gives no offer
- [ ] Put back returns app and settings
- [ ] No file of another app is ever in "surely"

## State, 2026-12-25
Built: steps 1 to 5. Files are only moved to the Trash, by `RemovedFiles`, which checks each one with `SafePaths` just before.
Different from the plan: "Never touch" is a list of apps that aren't
offered. Turning the tool off also deletes the undo list; the files stay in the Trash.
Not built: size and last use in the list, plug-ins, package receipts, Homebrew's own leftovers.
Limit: an app outside of the two Applications folders isn't known, so a folder it shares can look unshared.
Not tested by hand: everything in the list above. The tests use invented apps only.

### Changed 2026-12-25: asks at once
AppCleaner listens to the Trash and reacts at once. Snugbar now does the same in its own way: when a known app disappears, macOS is
asked where that file is now (`FilePlace`, by its number, without a permission). In the Trash means the user deleted it, so a window with the
files opens after about a second. An app that is gone without the Trash still waits 20 seconds, because updates look like that.
Putting the app back closes the window.

### Changed 2026-12-25: finds more, and Finder moves what macOS refuses
**Why files stayed:** macOS keeps `Containers` and files of the system from other apps. Snugbar only said so. Now it tries by itself first, and
hands everything refused to Finder in one request (`FinderTrash`). The first time, macOS asks whether Snugbar may use Finder; for files
of the system it asks for the password. If the user said no, a button opens the right page of System Settings.
Files of the system must pass `SafePaths.allowsWithPassword`: only directly in a known folder, never of macOS.

**What is found:** measured with the public removal lists of Homebrew, 3,942 apps with 20,883 paths. Found before: 69 %, now 83 %.
"Surely": 55 %, now 61 %. In a sample of 50 apps, no file of another app was in "surely".
New: IDs of helpers and extensions inside the app, its other names, 26 more places (recent documents, crash reports, receipts,
`.config`, `/Users/Shared`, ...), and spellings such as "Threat Dragon" and "threat-dragon". Matches by name are never chosen.

**Containers need Full Disk Access** (seen by the owner on macOS 27.3): Finder refuses too when an app without that access asks it. So Snugbar
says it in the window before anything is removed, with a button to System Settings, and offers the files again after the restart that
macOS wants. For these folders Finder isn't asked.

Not found: folders with an unrelated name, folders directly in the home folder (`~/.name`), files inside other apps' folders.
Limit: a background program of the system that was removed runs until the next restart.
Not tested by hand: the question of macOS about Finder, the password window, a real container.

### Added 2026-12-25: files of apps deleted earlier (step 6)
The window has a second list, "Deleted earlier". It is read only when the user opens it, never in the background.
`OrphanRules` starts from folders that macOS makes for apps: Containers, Application Scripts, Saved Application State, WebKit and
HTTPStorages. Preferences and receipts alone prove nothing, because command line tools have them too.
Something counts as installed when it is in the Applications folders, inside such an app, known to macOS, running, a plug-in in Library, or a
program that starts by itself and still exists. Helpers are shown as a part of their app.

| Group | When | Chosen at first |
|---|---|---|
| No longer on this Mac | No app of this maker is installed, and a folder has the ID itself | Files with the ID |
| Not sure | The maker has another app here, or only a cache or shared folder is left | Nothing |

Each app and each group has a box. The button below finds the files of all chosen apps, says how many and how large, and moves them after one
question. It takes only files with the ID; matches by name need a look at the single app. All of it is one entry in the list to put back.

Tried on the owner's Mac without changing anything: 8 apps in the first group, all files right. That run also found three mistakes that
the invented tests had missed (Adobe, a folder of Apple with a team code in front, bad names). They are now in the tests.
Limit: an app on a disk that isn't connected looks deleted. The window says so.
