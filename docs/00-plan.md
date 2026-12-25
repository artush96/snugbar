# Snugbar plan

- `active_profiles: [mobile-client]` (native desktop app). No server, so realtime-sockets, relational-db and
  public-api are inactive, and the server, contract and account rules are N/A.
- `supported_locales: [en]`
- Platform: macOS 14 or later, built-in trackpad or Magic Trackpad. Checked on macOS 27.2.1, arm64.

## Phases
| Phase | Scope | Status |
|---|---|---|
| 0 | Tooling, flavours, agent docs | Done. A clean clone passed every check on 2026-12-24 |
| 1 | Hold the key, choose a zone, run the action (`01-hold-pad.md`) | Done, checked by the owner on 2026-12-24 |
| 2a | Layout editor, app picker, shortcut recorder, saving (`02-layouts-and-settings.md`) | Done, checked by the owner |
| 2b | Several layouts, order, two-finger swipe, "Go to layout" | Done, checked by the owner |
| 2c | Settings and more actions | Done, checked by the owner |
| 2d | Automatic layout per app | Done, checked by the owner |
| 2e | Edge sliders, several actions, wide zones, import and export, Magic Trackpad (`03-sliders-steps-sharing.md`) | Built, waiting for the hands-on check |
| 2f | Control pad and always on (`04-control-pad.md`) | Built, waiting for the hands-on check |
| 2g | Sliders or buttons at all four edges, keyboard light, media time (`04-control-pad.md`) | Built, waiting for the hands-on check |
| 2i | Settings window with seven pages, search, dark mode and glass (`02-layouts-and-settings.md`) | Built, waiting for the hands-on check |
| 2h | Later: ready-made layout templates, zones taller than one row | Not started |
| 6 | Clipboard history (`05-clipboard-history.md`, research in `clipboard/`) | Steps 1 to 8 of 10 built (text, menu bar icon, images and files, screenshots, settings, everyday actions, words in images, clips on the trackpad). Step 8 is waiting for the hands-on check |
| 7 | Tools: sixteen utilities, each with its own switch (`tools/00-tools-plan.md`) | Planned and approved. Starts after the first release |
| 8 | Update in place (`06-update.md`) | Built, waiting for the hands-on check. Nothing looks for new versions online |
| 3 | Developer ID signing, notarization | Next, before the first release. Needs the owner's Developer ID certificate |
| 4 | Performance and safety audit | Not started |
| 5 | License, README, privacy note, icon, GitHub checks | Done. The owner creates the repository and the first release |

## Decisions
- 2026-12-24: the first name was ZonePad.
- 2026-12-24: the mockup is the approved design.
- 2026-12-24: touches are read only during a hold. Measured: 200 start and stop cycles on one device added no
  lasting threads, and the slowest start took 4 ms.
- 2026-12-24: Swift package plus a build script instead of an Xcode project, so nothing generated is hand-edited.
- 2026-12-24: bundle IDs are `app.snugbar.mac` and `app.snugbar.mac.dev`, chosen by the owner. They stay from the
  first release on: changing them loses permissions and settings. They stand for the domain `snugbar.app`, which the owner
  should register before the release.
- 2026-12-24: the owner approved groups A and B of the feature list. Swiping in any direction moves through one list.
- 2026-12-24: no script action, because an imported layout could then run harmful code. Links are http and https only.
- 2026-12-24: Snugbar will be published only on GitHub, as an open source project. No store, sales or license checks.
- 2026-12-24: the license is GPL-3.0. Downloads start free: signed ad hoc and not notarized, so people approve Snugbar once
  in System Settings, or build it themselves. Paying for notarization can come later if people use it.
- 2026-12-24: edge sliders are off until the user turns them on, so a tap near an edge never changes meaning by itself.
- 2026-12-24: a failed step stops the rest, so a shortcut is never pressed in the wrong app.
- 2026-12-24: an import lists every action before it is added, because layout files can come from strangers.
- 2026-12-24: the owner asked for a control pad that can work without the key. This replaces the rule that touches are
  read only during a hold: they are also read all the time, but only after the user turns on Always on.

- 2026-12-24: no App Store. GitHub only and open source, so every function can stay.
- 2026-12-24: downloads will be signed with the owner's Developer ID and notarized. This replaces the ad hoc signature.
- 2026-12-24: the app gets a new name before the first release, because it will be more than a trackpad pad.
- 2026-12-24: the new name is **Snugbar**. No Mac app or registered .app domain was found. The .com is taken, and no
  trademark check was made. Everything was renamed the same day. No version was released before, so the app has no code to
  take over old data. It still opens layout files exported under the old name.
- 2026-12-24: all code is written from scratch, nothing is copied from other projects.
- 2026-12-24: the clipboard history keeps the app a copy came from, for the preview.

## Accepted risks
- Clipboard: a secret whose app marks it later than 0.06 s, or never, can't be recognised. Search in 100,000 copies and the
  first opening are slightly over their goals. A completely full disk blocks reading and clearing. See `05-clipboard-history.md`.
- MultitouchSupport is private, so a macOS update can break it. Snugbar then reports that it can't read the trackpad.
- macOS 27.3 asks for System & App Protection Override with strong warnings. Not yet tested on 27.3.
- Three and four finger system swipes can't be blocked, so only one finger chooses a zone.
