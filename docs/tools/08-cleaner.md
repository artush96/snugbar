# Tool 8: Cleaner (like CleanMyMac, from the owner's `mac-cleaner`)

**Job:** the disk is full. What can go, and what does it cost me?

| | For | Against |
|---|---|---|
| CleanMyMac | Friendly, much in one place | Subscription, 423 MB, malware part did badly in one test `[REPORTED]` |
| `mac-cleaner` | Knows developer files best, open, dry run | Terminal only, deletes for good, password for much |
| Vorssaint Cleaner | Free, schedule | No map of the disk is mentioned |

## What we build
**From the script:** caches, logs, browsers, Electron apps, Xcode and simulators, Android, JetBrains, package managers, project
builds, Docker, unused apps, plug-ins, broken links and Dock icons, large and old files, device backups.
**New:**
1. A map of the disk: click into the biggest folders.
2. Duplicates: same size, then same content. At least one copy always stays.
3. For each group one sentence: what it is, what happens after deleting ("Xcode builds slower once").
4. Undo list, shared with tools 7 and 12.
5. A reminder when less than a chosen space is free. It never cleans by itself.

**Left out on purpose:** malware scan (a promise we can't keep), "free memory", removing languages from apps (breaks their
signature), deleting snapshots by default, a score that frightens.

## Risk levels
| Level | Example | Chosen at the start |
|---|---|---|
| Comes back by itself | Caches, DerivedData | Yes, after the first scan was looked at once |
| Look first | Old downloads, unused apps, simulators | No |
| Careful | Device backups, Docker data, Xcode archives | No, and a second question |

## Settings
| Setting | Start value |
|---|---|
| Groups to scan | All except developer tools; those on if Xcode, Docker or similar exist |
| Project folders | Empty, choose |
| Large file from | 500 MB |
| Unused app after | 90 days |
| Caches | To the Trash. Or delete at once |
| Never touch | List |
| Remind me below | 20 GB free, or Off |

## How it works
- A scan is its own low-priority process that sends results as it finds them. It ends after the scan, and all memory is free.
- The rules are a table in the core: path, group, level, sentence, app that must be closed. Adding one needs no new code.
- Only `SafeDelete` removes. Cleaning commands of other tools (`brew cleanup`, `docker`, `simctl`) are fixed texts with
  separate arguments, never built from file names.
- Space is only free after the Trash is emptied. The page says so and offers it.
- **Off:** nothing. The reminder is one check per hour and only when set.

## Steps
1. Rule table from the script, with tests against invented folders. 2. Scan process. 3. Result page. 4. Cleaning with undo.
5. Developer groups. 6. Map. 7. Duplicates. 8. Reminder.

## Tests
Compare with `maccleaner.py --report` on an invented home folder: same findings. Protected folders; links; files that change
during the scan; stopping in the middle; a full disk; cloud files that are not on the Mac must not be downloaded.

## Hands-on check
- [ ] The numbers match Finder for five big folders
- [ ] Cleaning Safari and Xcode caches, then both still work
- [ ] Undo returns a large file
- [ ] After closing the page no second process is left

## State, 2026-12-25
Built: steps 1 to 4, and the reminder. A scan of the owner's Mac took 16 seconds in its own process.
Different from the plan: caches also go to the Trash, never away at once. No command of another tool is run. macOS' own caches stay.
Not built: map of the disk, duplicates, Docker, unused apps, plug-ins, broken links, Android and JetBrains, simulators.
Not tested by hand: everything in the list above. Nothing on the owner's Mac was removed.
