# Tool 11: Archives (like The Unarchiver)

**Job:** double-click any archive and get a folder.

| | The Unarchiver | Keka | macOS |
|---|---|---|---|
| For | Many old formats, free | Also packs, locks with a password | Built in |
| Against | Last version March 2025, can't pack | More to set | Few formats |

## State, 2026-12-25
A first version is built: steps 1 to 7. Files: `ArchiveRules` in the core, `ArchiveProgram` (the process), `Archives` (the tool), `ArchiveView`.
- **Corrected:** `bsdtar` does not keep the "downloaded" mark on what it unpacks. `ArchiveProgram` puts it on every file itself, with a test.
- The password goes in through the input of the process. `bsdtar` reads it there when it has no terminal, so Snugbar starts it through
  itself (`--run-apart`), which first lets go of the terminal.
- A single file in `.gz`, `.bz2` or `.xz` goes through `/usr/bin/gzip`.
- Damaged archives give what could be saved, and say so. A wrong password gives nothing.

Open: packing with a password; 7z and rar with a password; the list shows files without a folder tree.

## What we build
1. Open: zip, 7z, rar, tar and its kinds, cab, iso, xar and more, by double-click or by dropping on the icon.
2. Always one folder. A single file inside comes out alone.
3. Look inside first and take only some files.
4. Passwords; names in old encodings (Cyrillic, Japanese) with a preview to choose.
5. Pack: zip and tar at first. With a password later.
6. After unpacking: keep the archive, or move it to the Trash.

## Settings
| Setting | Start value |
|---|---|
| Open these types with Snugbar | None until chosen |
| Unpack to | Same folder |
| Make a folder | When there is more than one item |
| Then | Show in Finder; keep the archive |
| Several archives | One after another |

## How it works
- Apple's own `/usr/bin/bsdtar`, as a separate process. macOS updates repair it. This matters: its library had several
  serious faults in 2026, some with rar files. A crash there doesn't reach us.
- Checked here: opens 7z and locked zip; refuses to write outside the folder.
- **Doesn't open:** locked 7z, and locked rar is expected to fail too. The code that could (unRAR) may not be put into a GPL app.
  XADMaster (LGPL-2.1) could be, if it holds no unRAR code: to be checked. Until then the page says so honestly.
- The password must not be on the command line, where other programs can read it. It is given through the input of the process.
- Limits against archive bombs: warn when the result is over 10 times bigger and over 5 GB, or when the disk would fill.
- Unpack into a hidden folder beside the target, check it, then move it in one step. Stop leaves nothing behind.
- **Off:** file types go back to the app from before. No process at any time except while unpacking.

## Steps
1. `ArchivePlan` in the core: names, folder or not, limits. 2. Process with progress and stop. 3. Window. 4. File types.
5. Password and encodings. 6. Look inside. 7. Pack.

## Tests
Made-up bad archives: `..`, absolute paths, links, a bomb, cut off, wrong password, 100,000 files, odd names.

## Hands-on check
- [ ] Ten real archives of different kinds
- [ ] An unpacked app still gets the macOS check at first start
- [ ] Stop in the middle leaves no files
- [ ] Turning the tool off gives the types back to The Unarchiver
