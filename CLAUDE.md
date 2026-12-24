# Snugbar

macOS menu bar app. Hold a key (Right Command by default) and the trackpad becomes a grid of buttons. A control pad
(sliders or buttons at the four edges, trackpad in the middle) can also work without the key. An action runs when the
finger lifts. Swift 6, SwiftUI and AppKit, no third-party dependencies.

## Commands
- `scripts/check.sh`: lint, build with warnings as errors, test. Must pass before a change is done.
- `scripts/build-app.sh dev|prod`: builds and signs `build/Snugbar Dev.app` or `build/Snugbar.app`.
- `scripts/build-app.sh release`: the zip for a GitHub release, in `build/release`. The version comes from `VERSION`.
- `SNUGBAR_SNAPSHOTS=<existing folder> swift test`: also writes the screens as PNG files.

## Layout
- `Sources/CMultitouch`: C types for the private MultitouchSupport framework.
- `Sources/SnugbarCore`: pure rules (grid, state machine, click and scroll filters, configuration). No AppKit. Test everything here.
- `Sources/Snugbar`: `Input` (key, touches, pointer), `Actions`, `Catalog` (installed apps, Apple Shortcuts), `Config`
  (saving, undo, starter layouts), `Clipboard` (watching, storing, pasting), `Tools` (parts with their own switch), `Pad` (model and controller), `UI`.
- `docs/00-plan.md` is the plan. `docs/NN-*.md` holds one document per feature.

## Hard constraints
- Read the trackpad only while the key is held, or while the user has turned on Always on. Never log or store key codes, touch positions or app names
  (two exceptions: the clipboard history keeps the app a copy came from, and `DeviceWatch` keeps which apps used the
  microphone or camera, in its own file that is deleted when the tool goes off).
- Clipboard: off until the user turns it on. Only `ClipStore` touches the history file, and `ClipRules.maySave` decides
  first. Never log clipboard content. Copied files are saved as links, never duplicated;
  only the words `WordReader` finds in images are kept. Tests use their own pasteboard and file, never the user's.
- The event tap is enabled only during a hold, the glide after a swipe, and a touch on a button or slider of an
  always-on pad (plus 0.4 s for a late click). It must fail open: a stuck pointer is the worst bug we can ship.
- The Mouse tool has its own event tap, only while a mouse is connected. It never touches trackpad or synthetic events, and
  sits after the pad's tap.
- The microphone is never recorded, only muted. The camera runs only while the mirror is open.
- No SwiftUI `App` or scene: macOS can open an empty window for it. Windows are made in AppKit.
- A swallowed mouse-down must have its mouse-up swallowed too, and never the reverse (`ClickFilter`).
- Only `ConfigStore` reads or writes the settings file. Old files must keep loading: add fields with defaults.
- Load private frameworks with `dlopen` and handle missing symbols. Never link them.
- A tool exists only while its switch is on (`ToolHost`). Its `stop` gives back everything; test 100 times on and off.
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
