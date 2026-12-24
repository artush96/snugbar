# Tool 15: Torrents (like Transmission)

**Job:** click a magnet link, get the files.

| | Transmission | qBittorrent and others |
|---|---|---|
| For | Small, Mac look, can be controlled, GPL | Search, automation |
| Against | Plain | Heavier, not Mac-like |

## Honest view
- Transmission is already free, light and good. Rebuilding its engine makes no sense; we would only add a window.
- It is the tool furthest from the rest. It brings a bundled network program, reports about illegal copies, and possibly
  warnings from virus scanners about the whole app.
- **Recommendation:** last, or not at all. A small middle way exists: a card that shows and controls the installed Transmission.

## Two ways
| | A: control the installed app | B: our own engine |
|---|---|---|
| Work | Small | Large |
| User needs | Transmission, with remote access turned on | Nothing |
| Rule "no dependencies" | Kept | One exception |
| Memory when off | 0 | 0 |

Start with A. Go to B only if it is used.

## What we build
1. Add by magnet link, file, or drop. Choose files before the start.
2. List with progress, speed, time left. Pause, go on, remove, remove with data (to the Trash, asks).
3. Speed limits, and slower at chosen hours.
4. Stop sharing at a ratio. A folder for finished files; then folder rules (tool 12) can take over.
5. Only over a chosen network connection, for people with a VPN. If it drops, everything stops.

## Settings
| Setting | Start value |
|---|---|
| Open magnet links and .torrent files | Off until chosen |
| Save to | Downloads |
| Download, upload limit | None, 100 KB/s |
| Stop sharing at ratio | 1.0 |
| At the same time | 3 |
| Keep awake while loading | Off (tool 1) |
| Only through this connection | Any |

## How it works (B)
- `transmission-daemon` 4.1.5 as a separate program inside the app, GPL-compatible. Built from the official source with a fixed
  checksum in the release script, signed by us, updated within days when a security fix comes out.
- It is controlled over the Mac's own address only, with a random port and a new password each start. The host check stays on.
- Its web page and remote access from other devices are off.
- **Runs only while a torrent is active.** Everything done or paused: it ends after 5 minutes.
- Names and sizes from torrents are untrusted: `..` and absolute paths are refused, long lists are cut.
- **Off:** the process ends, file types go back.

## Tests
A fake engine for the window. With the real one, only free files made for this (Linux images). Engine crash, wrong password, full
disk, connection drops.

## Hands-on check
- [ ] A Linux image from a magnet link, checksum right
- [ ] Turning the tool off ends the process
- [ ] With "only through VPN", turning the VPN off stops the traffic at once

## Decision
Way A, way B, or leave it out?
