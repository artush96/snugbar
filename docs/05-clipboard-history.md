# 05: Clipboard history

**Goal:** press ⌘ twice, find anything copied before, and paste it. Research: `clipboard/teardown-and-competitors.md`.
Screens and keys: `clipboard/ux-upgrade-spec.md`.

**Status:** steps 1 to 8 and the preview are built and checked by the owner. The audit (step 9) is done and waits for the
hands-on check of its fixes. Next is the release (step 10).

## Answers so far
| Question | Answer |
|---|---|
| Glass over other apps | Works: `glassEffect` in a floating panel takes typing, and the app in front stays in front. Seen in light and dark on macOS 27.2.1 |
| macOS 14 and 15 | Written with the system's blurred material, not seen on a real Mac yet |
| Full text search | Not used. macOS's own folds only Latin capitals when matching short words, so ZonePad stores a folded copy of the text and looks through it. In 100,000 copies the slowest search took 51 ms in a debug build |
| Siri on double ⌘ | The owner tried it and it works. ⌥ and ⌃ can be chosen instead |
| Noticing screenshots | macOS marks the file and gives it its real name at the end. ZonePad gets the message about 0.1 s after that |
| Floating thumbnail | macOS writes the file when the thumbnail goes away, so the copy is late by that time. Not measured by hand yet |
| Desktop permission | The app asks by opening the folder once. Needs the owner to see macOS's question |

## Limits
The app a copy came from is the one in front when the copy is noticed. macOS doesn't say who really wrote it.
Text over 10 MB is skipped. Words after the first 20,000 characters of a copy are not searched.

## Notes on step 2
- The old menu window is gone. Its warning, permission button and pad switch are in the two-finger menu. The picture of
  the current layout was dropped: the pad itself shows it.
- Pause stays on after a restart, so nothing is saved again without the user asking for it.
- Undo in the layout editor never touches the clipboard settings, so it can't turn saving back on.
- Without permission the double tap can't work, but the icon still opens the history, with a button to allow access.

## Notes on step 3
- **Links only.** The owner decided on 2026-12-24 that copied files are never duplicated. Pasting gives the file as it is
  now. After it is moved, renamed or deleted, the row says so and nothing is pasted.
- When both text and a picture are copied, text wins, unless the text is only a web address.
- A thumbnail opens the original file. For files on the Desktop, in Documents or in Downloads, macOS may ask once whether
  ZonePad may do that. After a no, the row shows an icon and pasting still works.
- Files in iCloud that aren't downloaded, and files on servers, show an icon and are never opened.

## Notes on step 4
- One switch, **Copy new screenshots**, on by default. It works only while the history is on and not paused.
- **Skip next copy** also counts for a screenshot.
- A screenshot never replaces something copied after it was taken. It still joins the history.
- An old screenshot that is moved or renamed is not a new one.
- If macOS refuses the folder, What to save says so, with buttons to allow it and to try again.
- No recording was found on the owner's Mac, so it is not confirmed that macOS marks recordings in the same way.

## Notes on step 5
- A lower limit, a shorter age or less space first says how many copies it would delete, and asks.
- Age counts from the last time a copy was made or used. It is checked every hour and when the history opens.
- **Clear when quitting** also runs at the next start, in case ZonePad was forced to quit. Quitting waits at most 3 s.
- Turning a kind off stops new copies of it. What is already saved stays.
- Excluded apps are recognised by the app in front when the copy is noticed. Screenshots don't belong to an app, so
  this list doesn't affect them.

## Notes on step 6
- **Pins** come first in every filter, in the order the user gives them, and also have their own filter. They never count for a limit, and "All except pinned" and "Clear when quitting" leave them.
- **A name** belongs to a pin. It is typed in the search field's place, so no dialog opens. Unpinning removes it.
- **Delete** hides the copy, and ⌘Z brings it back until the window closes. Then it is really deleted, also after a crash.
- **Several copies** are pasted in the order they were chosen. Neighbouring texts are joined line by line, without
  formatting, and neighbouring files go as one group. Different kinds are pasted one after another, 0.4 s apart. If
  something new is copied meanwhile, the rest is not pasted.
- **Open** (⌘O or the button in the row) uses the default app for links, pictures and files. Apps and scripts are only
  shown in Finder, so nothing starts by accident. ⌘R shows any file in Finder.
- **Colours** are `#A1B2C3`, `#fab`, `rgb()` and `rgba()`. `#123` stays text, because it is usually a number.
- **The recorded shortcut** uses macOS's own service, so it works without the Accessibility permission. It needs ⌘, ⌥
  or ⌃, so it can't block typing.
- In 100,000 copies the slowest search takes about 55 ms and saving about 1 ms, in a debug build.

## Notes on step 7
- macOS's own text recognition, on this Mac only. Measured on 2880 × 1800 pictures: 0.15 to 0.3 s each.
- **The first picture ever takes about 40 s**, because macOS prepares its model. This happens in the background.
- **Languages:** 33 variants on macOS 27, such as English, French, German, Spanish, Russian, Ukrainian, Arabic, Hindi,
  Chinese, Japanese and Korean. **Armenian is not one of them**, so Armenian words in a picture are not found.
- One picture at a time, newest first, with a short pause. Pictures already in the history are read too. In a separate
  test the memory stayed near 120 MB, 50 MB of it the test's own picture.
- A picture is marked before it is read. If it makes macOS fail, it is skipped at the next start.
- The words are saved in the history file, also for linked files. Turning the setting off erases them.
- Copying the same file again reads it again, as it may have changed. Up to 10 pictures per copy are read.
- Pictures over 16 million pixels are made smaller first, so very small text in them may be missed.

## Notes on step 8
- Two new actions for any button: **Open clipboard history** and **Paste copy** 1 to 16. They also work as one of
  several actions, on a control pad, and in imported layouts, where the review shows them like any other action.
- The **Clips** layout has the last 11 copies and the history in the corner. It is an ordinary layout, added with a
  button under Open and paste, because the history is off for new users.
- The copies are read once when the key goes down. A button pastes what it shows, also when something new is copied
  during the hold. An always-on pad has no such moment, so it pastes the newest at that time.
- Pasting from a button doesn't move the copy to the top, so every button keeps its place.
- A button without a copy is dim and does nothing. With the history off, buttons show their names and open the window
  that explains it.
- The pad shows the copies on screen, so others can read them, for example in a shared screen. The settings say so.

## Preview at the pointer, asked for on 2026-12-24
- The pointer rests 0.45 s on a row: a small window opens beside it with the whole text, the app, the time and the length.
  Pictures and videos are shown larger, several files as a list of places.
- It opens to the right and below, so moving straight down still reaches the next rows. To scroll, move into it.
- Any key, click, scrolling in the list or a new search closes it. When the history opens under a resting pointer, nothing
  shows until the pointer moves.
- The keyboard stays in the search field. VoiceOver hears the app and time with the row.
- Liquid Glass, like the history (changed on 2026-12-24, it was opaque first). A light veil on the glass keeps the text
  readable over the list, and a shadow lifts it off. Solid when Reduce transparency is on.
- On top: the app's icon and name, the time, and the length as a small label. Below: the copy. Pictures fill the width,
  colours show a large sample, and long text fades at the edges as a sign that there is more.
- It fades in. A growing window looked nice, but scaling moved long text away from its first line.
- Only visible lines are laid out. 9 MB without a single line break opens in 0.3 s in a debug build. Such lines get extra
  breaks in the preview only; pasting is unchanged.
- **App and time** are saved from now on (file version 6). For older copies the app is unknown, and the time is shown as
  "Last used". Copying the same thing in another app changes both; pasting changes neither.
- Turn it off under Open and paste.

- [ ] Rest on a short, a long and a picture row; scroll the long one with two fingers
- [ ] Go from row to row, and straight down past an open preview
- [ ] Typing still searches while a preview is open
- [ ] The app is right for Safari, Notes and a screenshot
- [ ] At the right and lower edge of the screen, and on a second screen

## Changes the owner asked for after step 8
- **Pins on top:** a new pin goes below the others. ⌥↑ and ⌥↓ or dragging change the order. Using a pin doesn't move it.
  The clipboard always holds what was used last, and a fresh window starts at the last copy, so ⌘⌘ Return is unchanged.
- **← and →** change the filter. While there is text in the search field, they move the cursor first.
- **Open button** in each row that can be opened. A picture without a file is written to a temporary file for the other
  app, which is removed when ZonePad quits or starts.
- **Hover** marks rows, filters and buttons under the pointer.
- **Menu bar icon:** five to choose from in General. Pause and problems keep their own icons.
- **The hint in the search field** is drawn by ZonePad, because macOS drew it too low and cut it off.

## Scope
| Group | Features |
|---|---|
| Asked for | Double ⌘, Spotlight-like panel with search, 100 items by default or any number up to unlimited, images, videos, screenshots to the clipboard (on by default), icon click opens the history, gear beside the search, two-finger tap for Settings and Quit |
| Recommended | Pins with names, type filter, preview, plain paste, ⌘1 to ⌘9, delete with undo, delete by time, pause and skip next, excluded apps, words in images, paste several, sound |
| Only in ZonePad | Clips as trackpad buttons, an "Open clipboard history" action for any button |
| Later | Pin groups, edit before pasting, drag out of the panel, Apple Shortcuts actions, import from Maccy |
| Not planned | Sync, link previews, AI, encrypted history (reasons in the UX spec) |

## Settings and defaults
| Setting | Choices | Default |
|---|---|---|
| Save clipboard history | On, off | On, after the first-run screen explains it |
| Open with | Double ⌘, double ⌥, double ⌃, or a recorded shortcut | Double ⌘ |
| Keep | 50, 100, 500, 1,000, 5,000, another number, unlimited | 100 |
| Remove after | Never, 1 day, 1 week, 1 month, 1 year | Never |
| Save | Text, images, videos and files, each on or off | All on |
| Space for pictures without a file | 1, 2, 5, 10 GB, no limit | 2 GB, oldest first. Shows what is used |
| Copy new screenshots | On, off | On |
| Return | Pastes, only copies | Pastes |
| Paste as plain text | Always, only with ⇧ | Only with ⇧ |
| Find words in images | On, off | On |
| Preview at the pointer | On, off | On |
| Excluded apps | A list | Passwords, Keychain Access and common password managers |
| Clear when quitting | On, off | Off |

Pinned items never count and are never removed by a limit.

## Rules
- **Double ⌘:** two taps, each under 0.25 s and at most 0.3 s apart, with no other key or click between them.
  It opens on the second release. ⌘C twice therefore never opens it, and holding Right ⌘ still opens the trackpad pad.
  Only modifier keys are looked at.
- **Saving:** never when marked concealed, transient or auto-generated, from an excluded app, or while paused. The same
  content again moves to the top.
- **Our own paste** is marked, so it isn't saved as a new copy.
- **Screenshot:** a new file in the screenshot folder that macOS marked as a screenshot. The history gets a link to it, and
  the clipboard gets the file and the picture, so it pastes everywhere. If the user copied something after taking it, it only joins the history, so it never replaces
  a newer copy.
- **Pasting:** the panel closes, the item goes on the clipboard, then ⌘V is sent to the app that was in front. Without
  permission it only copies.

## Steps
Each step ends with something the owner can try. The next one starts after that check.

### Step 0: Answer the open risks with small tests
1. Double ⌘ while Siri uses it: does Siri open as well, and where is the setting on macOS 27?
2. Screenshots: does watching the Desktop show a folder permission, and how long does the floating thumbnail delay the
   file? About 5 s is expected.
3. Clipboard set to "ask" for ZonePad: which text appears, and does the watcher stay quiet after "never"?
4. A glass panel that takes typing over a full screen app without activating ZonePad, readable on bright and dark
   wallpapers, with the fallback for macOS 14 and 15.
5. Full text search in the SQLite of macOS 14, the oldest version we support.

**Done when:** each answer is written here with its evidence, and changes the plan if it must.

### Step 1: Text, from copy to paste
1. Store: database, unique hash, limit of 100, damaged file kept aside.
2. Watcher: 5 checks a second (4 before the audit), ignore rules, formats kept together.
3. Double ⌘ detector.
4. Panel: search, list, arrows, Return, Esc, empty and nothing-found states.
5. Paste into the app in front, or copy without permission.

**Done when:** copied text in 5 apps comes back with ⌘⌘ Return. Tests cover every rule above. A copied password from
Passwords is not saved.

### Step 2: The menu bar icon
1. `NSStatusItem`: click opens the panel, two-finger tap or right click opens the menu.
2. Menu: Pause, Skip next copy, Trackpad pad, Settings, Quit. The icon shows a pause.
3. Gear beside the search. Today's pad problems and permission button get their new place.

**Done when:** everything the old menu could do is still reachable, and VoiceOver reads the icon and menu.

### Step 3: Images, videos and files
1. Copied files, images, videos and screenshots that exist on disk: a link to where they are, never a copy.
2. Pictures without a file, such as from a web page: stored as PNG, because there is no place to link to.
3. Thumbnails in the rows, made at display size and kept in memory only, with a capped cache.
4. A limit for the space of stored pictures, and removal of pictures nothing uses.

**Done when:** a picture from a web page, 3 files at once and a video paste from the list, and a deleted file says so.

### Step 4: Screenshots
1. Watch the folder macOS uses, also after the user changes it.
2. Link in the history, and the file with its picture on the clipboard, with the newer-copy rule.
3. The first-run text says that macOS may ask about the Desktop. Declining leaves everything else working.
4. Recordings join the history only.

**Done when:** ⌘⇧4, then ⌘V pastes it, and the file is still on the Desktop.

### Step 5: Settings and privacy
1. The Clipboard tab with everything in the table above.
2. Excluded apps, type switches, clear now, clear when quitting.
3. First-run screen: what is saved, where, and the Siri setting if step 0 needs it.
4. `PRIVACY.md`, `SECURITY.md`, `README.md` and `CLAUDE.md`. Changed later: since the preview, the history also stores
   which app a copy came from.

**Done when:** each setting has a test or a hands-on check, and lowering the limit says how many items it removes first.

### Step 6: Everyday actions
1. Pins with names and their own filter. Clear the last hour or day. A recorded shortcut for opening.
2. Type filter, ⌘1 to ⌘9, plain paste, copy only, delete with undo, ⌘K menu.
3. Links, email addresses and colours recognised, with Open link and a colour sample.
4. Select several and paste them in order.

**Done when:** every action works with the keyboard alone and appears in ⌘K with its key.

### Step 7: Words in images
1. Read text in the background at low priority, one picture at a time. The first run loads a model for about 40 s.
2. Search it, and Copy text from image.

**Done when:** a screenshot is found by a word in it, and the app stays responsive during the first run.

### Step 8: Clips on the trackpad
1. An "Open clipboard history" action for any button.
2. A "Recent clips" layout whose buttons are the last copies. Lift to paste.
3. Secret-looking or excluded copies never show, as they are never saved.

**Done when:** hold Right ⌘, lift on a clip, and it is pasted.

### Step 9: Audit
| Measure | Goal |
|---|---|
| Panel visible after double ⌘ | Under 100 ms |
| Search per letter, 100,000 items | Under 50 ms |
| CPU while idle | Under 0.5% |
| Memory after 24 hours and 2,000 copies | Under 120 MB, not growing |
| Copies lost in 500 quick ones | 0 at 0.3 s apart |
| Pointer and trackpad behaviour | Same as before |

Also: a numbered list of findings, an old settings file, a full disk, quitting during a save, large text, VoiceOver,
Intel and macOS 14 where a machine is available.

**Done when:** no serious finding is open, and accepted risks are written in `00-plan.md`.

#### Results, 2026-12-24
Measured on an M2 MacBook with macOS 27.2.1, with a release build, invented copies and private clipboards.

| Measure | Goal | Before | After |
|---|---|---|---|
| Window ready, first time after start | 100 ms | 210 to 260 ms | about 120 ms |
| Window ready, later | 100 ms | 36 ms | 39 ms, 52 ms with 100,000 copies |
| Slowest search in 100,000 copies | 50 ms | 57 ms | 57 ms |
| CPU while idle | 0.5% | 0.06% | 0.08 to 0.11% |
| Memory after 2,000 copies, 200 of them pictures | 120 MB | 80 MB | 83 MB |
| Copies lost, 0.3 s apart | 0 | 0 of 500 | 0 of 500 |
| The same, from an app that writes slowly | 0 | 10 of 125 | 0 of 125 |
| Secrets saved, from an app that adds the mark late | 0 | 11 of 125 | 0 of 125 |
| Damage after 30 forced quits while saving | 0 | 0 | 0 |

**Findings.** All are fixed, each with a test in `ClipboardAuditTests` unless noted.

| # | Weight | Finding | Fix |
|---|---|---|---|
| 1 | Serious | Apps write a copy in steps that macOS counts as one change. Between them, a password could be saved before its secret mark arrived | Every copy is read 0.06 s after it was noticed, and its marks are checked before and after |
| 2 | Serious | For the same reason, a copy could be lost when the clipboard was still empty | An empty clipboard is looked at again, up to 8 times |
| 3 | Serious | Copying in a password app and switching at once counted as a copy from the next app | The copy belongs to the app that was just left |
| 4 | Medium | Links over 200 characters opened cut off | The whole text is used |
| 5 | Medium | "Clear last hour" also deleted old copies that were only used in that hour | Counts from when it was copied |
| 6 | Medium | "Clear everything" left damaged histories that had been set aside | They are removed too |
| 7 | Medium | With a full disk, the window said "Nothing copied yet" | It says that the history can't be opened and nothing is deleted |
| 8 | Medium | Compiled AppleScripts, Terminal settings, internet locations, and links or aliases to apps were opened | They are only shown in Finder |
| 9 | Low | With little space, clearing could delete the copies and still report a failure | Making the file smaller is optional |
| 10 | Low | A damaged history left its journal beside the new one | Moved with it |
| 11 | Low | A copy from an iPhone was shown as made in the app in front | Shown as "Another device" |
| 12 | Low | A preview that was no longer wanted could close the next one | Checked first. No own test |
| 13 | Low | The first opening was slow | Prepared 2 s after start, only while the history is on. Measured, no own test |

**Also checked:** a full disk (72 of 72 copies were back and undamaged once there was space), texts of 9 MB (at most 45 ms
on the main thread), old settings and history files, and an Intel build through Rosetta.

**Accepted:** search is 7 ms over its goal, only with 100,000 copies. The first opening is 20 ms over. On a completely
full disk the history can be neither read nor cleared until there is some space.

**Not checked:** a real Intel Mac, macOS 14 and 15, VoiceOver by ear, 24 hours of real use, Universal Clipboard with a real
iPhone, and large pictures on a slow network.

### Step 10: Release
1. README with pictures, the one official download address and a warning about copies.
2. Version, change list, release zip, clean clone check.
3. The owner uploads. Notarization stays optional.

**Done when:** a person without the project installs it from GitHub and pastes an old copy.

## Risks
| Risk | What we do |
|---|---|
| Siri also uses double ⌘ | Explain the setting, offer double ⌥ or a shortcut |
| Apple starts asking before apps read the clipboard | Handle "ask" and "never", explain what to choose |
| Floating thumbnail delays the screenshot file | Say so. The user can turn it off, or ⌃ with the shortcut copies at once |
| Private things in the history | Marked copies never saved, excluded apps, pause, clear. An app that doesn't mark a secret can't be recognised |
| The history isn't encrypted by ZonePad | Readable only by the user's account; FileVault protects the disk; said plainly |
| A copy replaced within 0.3 s is missed | Accepted, as in other apps that check on a timer |
| Two clipboard apps at once, such as Maccy | Both work. The first-run screen suggests using one |

## Decisions
Decided on 2026-12-24: glass, compact, no preview. Return pastes, pictures get 2 GB, and step 8 is in the first
release; these three were recommended and not objected to.
