# ZonePad plan

- `active_profiles: [mobile-client]` (native desktop app). No server, so realtime-sockets, relational-db and
  public-api are inactive, and the server, contract and account rules are N/A.
- `supported_locales: [en]`
- Platform: macOS 14 or later, built-in trackpad. Checked on macOS 27.2.1, arm64.

## Phases
| Phase | Scope | Status |
|---|---|---|
| 0 | Tooling, flavours, agent docs | Done, except the clean clone check, which needs a first commit |
| 1 | Hold the key, choose a zone, run the action (`01-hold-pad.md`) | Built, waiting for the hands-on check |
| 2a | Layout editor: names, actions, grid size, saved layout | Not started |
| 2b | General settings: key, pad position, tap feedback, open at login | Not started |
| 3 | Developer ID signing, notarization, updates | Not started |
| 4 | Performance and safety audit | Not started |
| 5 | Privacy policy, website, release | Not started |

## Decisions
- 2026-12-24: the name is ZonePad. No trademark or domain check has been made.
- 2026-12-24: the mockup is the approved design.
- 2026-12-24: touches are read only during a hold. Measured: 200 start and stop cycles on one device added no
  lasting threads, and the slowest start took 4 ms.
- 2026-12-24: Swift package plus a build script instead of an Xcode project, so nothing generated is hand-edited.
- 2026-12-24: bundle IDs are `app.zonepad.mac` and `app.zonepad.mac.dev`. Change them before the first release if
  the owner registers another domain; changing later loses permissions and settings.

## Accepted risks
- MultitouchSupport is private, so a macOS update can break it. ZonePad then reports that it can't read the trackpad.
- macOS 27.3 asks for System & App Protection Override with strong warnings. Not yet tested on 27.3.
- Three and four finger system swipes can't be blocked, so only one finger chooses a zone.
