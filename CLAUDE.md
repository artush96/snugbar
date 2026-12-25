# Snugbar

macOS menu bar app. Hold a key (Right Command by default) and the trackpad becomes a grid of buttons. A control pad
(sliders or buttons at the four edges, trackpad in the middle) can also work without the key. An action runs when the
finger lifts. Swift 6, SwiftUI and AppKit, no third-party dependencies.

## Commands
- `scripts/check.sh`: lint, build with warnings as errors, test. Must pass before a change is done.
- `scripts/build-app.sh dev|prod`: builds and signs `build/Snugbar Dev.app` or `build/Snugbar.app`.
- `scripts/build-app.sh release`: the disk image and the zip for a GitHub release, in `build/release` (`scripts/make-dmg.sh` makes the image). The version comes from `VERSION`.
- `SNUGBAR_SNAPSHOTS=<existing folder> swift test`: also writes the screens as PNG files.

## Layout
- `Sources/CMultitouch`: C types for the private MultitouchSupport framework.
- `Sources/SnugbarCore`: pure rules (grid, state machine, click and scroll filters, configuration). No AppKit. Test everything here.
- `Sources/Snugbar`: `Input` (key, touches, pointer), `Actions`, `Catalog` (installed apps, Apple Shortcuts), `Config`
  (saving, undo, starter layouts), `Clipboard` (watching, storing, pasting), `Tools` (parts with their own switch), `Torrents` (network and disk, in a process of its own), `Pad` (model and controller), `Update` (a new version takes the place of the running one), `UI`.
- `Sources/SnugbarLid`: the small helper for the lid, with system rights.
- `docs/` is only on the owner's Mac and not in git: `00-plan.md` is the plan, the others hold one document per feature. Keep them up to
  date, and never link to them from a public file. Pictures of the README are in `.github/images`.

## Hard constraints
- Read the trackpad only while the key is held, or while Always on is on (the start setting for new users). Never log or store key codes, touch positions or app names.
  Exceptions, each in a file of its own: the app a clipboard copy came from; `DeviceWatch` (who used the microphone or camera)
  and `Uninstaller` (installed apps), both deleted when the tool goes off; and the recording of `ShowKeys`.
  File names are kept only in the diary of `FolderRules` and the shelf of `Notch`, never logged, and deleted the same way.
- `ShowKeys` reads keys only while it shows or records. That starts only by hand, always ends by itself, never survives a restart,
  and always has the red sign in the menu bar. Recording starts only from its settings page. Nothing while secure input is on.
- Only `RemovedFiles` removes files of the user: to the Trash, after `SafePaths` agreed, and only what the user chose. Never make
  `SafePaths` wider without a test. Tests use `TemporaryMac`, never the user's folders or Trash. The two exceptions are our
  own data, and the key recording, which the user deletes for good.
  What macOS refuses, `RemovedFiles` may hand to Finder (`FinderTrash`), after `SafePaths.allowsWithPassword`. We never handle the password.
  `SafePaths.allowsByHand` is wider and only for files the user drags to the Trash of the Dock. Never use it for files a tool chose.
- Only Finder empties the Trash (`FinderTrash.empty`), after the user said yes in our own question. Whether it is full is seen from the
  entry of the folder, never by reading it.
- Only `RuleFiles` moves files by itself, for rules the user turned on after seeing which files they take. It never replaces a
  file, and everything but a shortcut can be undone. A rule that can't be fully read must not run.
- Only `DroppedFiles` moves or copies what the user drops on a folder of the Dock. It never replaces or removes a file. The names of the last
  move stay in memory, for "Put Back".
- Archives are untrusted: only `ArchiveProgram` opens them, in a process of its own, into a hidden folder first. Everything unpacked
  gets the quarantine mark of its archive. A password is never an argument.
- Only `AppleDockSwitch` changes Apple's Dock: the settings from before are saved first, and its guard process gives them back. Never hide
  that Dock without both. Tests use `FakeAppleDock`, never the real one.
- In full screen macOS ignores the long delay of its hidden Dock, so `AppleDockSwitch` also keeps it at another edge than ours
  (`AppleDockBefore.side`). `FullScreen` reads only the kind of the space of each screen.
- Only `AppWindows` reads titles and takes pictures of windows, for the previews and minimised windows of `Dock`. Both stay in memory, are never
  logged, and go when the window, the app or the switch goes. Ask for Screen Recording only from a button.
- Sounds and icons of macOS are used from where they lie (`DockSound`), never copied into the project. The path of a finished download, which
  browsers announce, is only compared with the folders in the Dock and then forgotten.
- To hide itself, `Dock` reads only places and sizes of windows. Its window is only as large as the glass while the pointer is away.
  Places are written as along and away from the edge (`DockGeometry`), never for one side. What differs per screen is in `DockPlace`.
  It reads a folder only when the user opens it or chose to show it as a stack.
- The calendar is read only while its card in the notch is open, or while the user has the meeting widget in the Dock. Never saved or logged.
- Only `DockNote` touches the note of the Dock. The user wrote it, so it stays when the widget or the Dock goes.
- The cleaner scans in a process of its own that only reads. Names given to `launchctl` are always separate arguments.
- Wait for a process with `ProcessEnd`, never `waitUntilExit`: it can hang.
- Clipboard: off until the user turns it on. Only `ClipStore` touches the history file, and `ClipRules.maySave` decides
  first. Never log clipboard content. Copied files are saved as links, never duplicated;
  only the words `WordReader` finds in images are kept. Tests use their own pasteboard and file, never the user's.
- The event tap is enabled only during a hold, the glide after a swipe, and a touch on a button or slider of an
  always-on pad (plus 0.4 s for a late click). It must fail open: a stuck pointer is the worst bug we can ship.
- The Mouse tool has its own event tap, only while a mouse is connected. It never touches trackpad or synthetic events, and
  sits after the pad's tap.
- The microphone is never recorded, only muted. The camera runs only while the mirror is open.
- Show windows with `bringUp`, never with `activate()` alone: that leaves them below the app in front.
  Their owner tells `StagePresence` when they close.
- No SwiftUI `App` or scene: macOS can open an empty window for it. Windows are made in AppKit.
- A swallowed mouse-down must have its mouse-up swallowed too, and never the reverse (`ClickFilter`).
- Only `ConfigStore` reads or writes the settings file. Old files must keep loading: add fields with defaults.
- Load private frameworks with `dlopen` and handle missing symbols. Never link them.
- Windows of tools come from `ToolWindows`, one per tool, and close with their tool.
- A tool exists only while its switch is on (`ToolHost`). Its `stop` gives back everything; test 100 times on and off.
- Only `AppUpdate` replaces the app, and only by a version that meets the signing requirement of the old one. The old one is kept until the
  new one runs. What goes on is passed in `Handover`: a tool that hides or mutes something gives it back if the new version never comes.
- `UpdatePackage` takes a new version out of a zip (with `ArchiveProgram`) or a disk image (read-only, not shown) into our own folder. Nothing in it
  is opened, and its quarantine mark is kept, until `AppUpdate` has agreed to the copy. Never follow a link in it.
- Only `GitHubReleases` and the torrent process use the network. `GitHubReleases`: after the user turned it on or clicked, one fixed
  address, nothing about the user in it. Never open an address from the answer. Tests never use the network, only this Mac itself.
- Everything from other people in `Torrents` is untrusted. It is read only in a process of its own, which runs only while there is something
  to do. Damaged input must never crash it. Names go through `SafeName`, pieces are written only when their hash is right, and only
  `TorrentDisk` writes: never into a file it didn't make, and with the quarantine mark. Never connect to this Mac or devices at home.
  With "Only over a VPN", every connection comes from `NetWay` and is tied to the VPN; without one, nothing connects.
- Only `AwakeWatcher` looks at the Mac for the rules of Keep awake, and only at what a rule that is on needs. Nothing of it is stored or
  logged. Without a session or a rule, `KeepAwake` listens to nothing. 
- `SnugbarLid` is the only part with system rights, and all it can do is turn sleep off and on. It talks only to a Snugbar of the same signer,
  and gives sleep back by itself when Snugbar ends, hangs or is silent. Never add another ability to it. Tests never register it.
- `PasswordFocus` only brings the window of macOS forward. We never see or handle the password or fingerprint.
- `NowPlaying` reads times only, never titles or which app plays.
- Reuse the multitouch devices. Ask for new ones only when one was connected or removed, and never register one twice.
- Imported layouts are untrusted: check them in `LayoutFile` and show every action before adding them. No script action.
- Ask for the permission only from a button (`Permission.request`).
- Colours, sizes and type come from `Theme`. User-facing words come from `Strings`.
- No sandbox and no Mac App Store: the private framework rules both out.
- Write everything ourselves. Other projects are for ideas only: never copy their code, icons or texts.

## Guardrails
- The owner makes all commits. Propose a message; do not run commit, push, reset or rebase.
- Follow the owner's product engineering prompt: one slice at a time, evidence before "done".
