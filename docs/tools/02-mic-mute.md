# Tool 2: Mic mute (like MuteKey)

**Job:** mute myself in any call with one key, and be sure of it.

| | MuteKey | Mutify and Mic Drop |
|---|---|---|
| For | Free, push to talk, choose the device | Overlay, push to mute, AirPods stem |
| Against | Toggle and push to talk can't be used together | Paid |

## What we build
1. One shortcut that mutes and unmutes. A second one for push to talk. Both can be set.
2. Push to mute (cough button).
3. A clear sign: menu bar icon, a short message on screen, later the notch.
4. All microphones, or only the one in use. A new microphone gets the same state.
5. A trackpad button that shows the present state.

## Settings
| Setting | Start value |
|---|---|
| Mute or unmute | No shortcut |
| Hold to talk, hold to mute | No shortcut |
| Which microphones | All |
| Message on screen, sound | On, off |
| Mute when Snugbar opens | Off |
| Remind me when I speak while muted | Left out: it would have to listen |

## How it works
- CoreAudio mute of each input device; tested as settable for the built-in microphone, no permission. A device without a
  mute gets its input volume set to 0, and the old volume is kept and restored.
- A listener on the device notices when another app changes it, so the sign is never wrong.
- Holding uses the existing `HotKey`, which must also report the release of the key.
- **Off or quit:** the state from before is restored, listeners removed. After a crash the next start restores it.
- **Limit, shown on the page:** this mutes at the Mac. The call app may show you as unmuted, and an app that uses a device
  in its own way could still hear.

## State, 2026-12-24
Built: mute and unmute, one key to hold, message, sign, menu line, trackpad action, all microphones.

- One hold shortcut does both jobs: it gives the other state while it is held. So "hold to talk" and "hold to mute" are one.
- What was muted is remembered in the preferences while it is muted, and given back at the next start after a crash.
- A microphone that macOS can't mute is never shown as muted.
- Not built: choosing one microphone, a sound, mute at start, the present state on the trackpad button.
- Tested with stand-ins, never by muting the real microphone.

## Steps
1. `MuteState` rules in the core. 2. Device layer with listeners. 3. Shortcuts with release. 4. Sign and page. 5. Zone action.

## Tests
Fake device layer: connect and remove while muted, device without mute, hold during toggle, restore after a crash.

## Hands-on check
- [ ] Muted in a real call, nobody hears you; unmuted, they do
- [ ] AirPods connected while muted are muted too
- [ ] Changing it in System Settings changes our sign
- [ ] Quitting gives back the old volume
