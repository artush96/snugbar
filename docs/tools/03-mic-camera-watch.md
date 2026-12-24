# Tool 3: Mic and camera watch (like Micro Snitch)

**Job:** know who used my microphone or camera, also when I was not looking.

| | Micro Snitch | OverSight | macOS itself |
|---|---|---|---|
| For | Very light, log | Names the app, can block, free | Orange and green dot, built in |
| Against | Its page doesn't mention app names | Needs an administrator account; can't always name the app | No history, easy to miss |

macOS already shows dots, so only the **history** and the **alert** are worth building.

## What we build
1. A list: app, microphone or camera, start, length.
2. A message when use starts. Per app: "Don't tell me again".
3. Alert only when the screen is locked or nobody touched the Mac for 5 minutes.
4. A sign in the menu bar while one is in use.

Left out: blocking. It would mean killing other apps.

## Settings
| Setting | Start value |
|---|---|
| Watch microphone, watch camera | On, on |
| Tell me | When a new app starts. Or always, or only when I'm away, or never |
| Quiet apps | Empty |
| Keep the list for | 30 days, or 7, 90, Off |
| Clear the list | Button |

## How it works
- CoreAudio tells when a device starts, and lists the programs using audio input (macOS 14.2 and later). CoreMediaIO tells
  when a camera is on. Both read without permission on this Mac. No sound or picture is ever read.
- There is no public way to learn which app uses the camera. The list then shows "Camera" and the front app as "probably",
  clearly marked, or nothing.
- **Privacy:** the project rule forbids storing app names in logs. This list is app names, so: only on this Mac, only while the
  tool is on, own small file, never in the system log, cleared when the tool is turned off (it asks first).
- **Off:** listeners removed, no polling at any time.

## State, 2026-12-24
Built: the list, messages, length, "while you were away", keeping for 7, 30 or 90 days, clearing.

- "Tell me" is about apps that aren't in the list yet, every use, or nothing. This replaces "don't tell me again".
- Helpers inside an app count as that app. The camera shows the app that was in front, marked "Probably".
- Turning the tool off deletes the list. The switch says so.
- Our own mirror is left out. If another app uses the camera while the mirror is open, that is missed until the next change.
- On macOS 14.0 and 14.1 there is no app name for the microphone.
- Not built: a sign in the menu bar, a list of quiet apps, alerts only when away.

## Steps
1. `UseLog` rules in the core: join short gaps, lengths, cleaning up. 2. Microphone listener. 3. Camera listener.
4. Messages. 5. Page with the list.

## Tests
Two apps at once; device removed during use; sleep during use; gap under 2 seconds joins; file cap.

## Hands-on check
- [ ] A voice memo and a video call appear with the right times
- [ ] The camera line never claims an app as certain
- [ ] "Don't tell me again" works, the list still has the entry
