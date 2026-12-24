# Tool 1: Keep awake (like Amphetamine)

**Job:** the Mac must not sleep during a download, a long build or a talk.

| | Amphetamine | KeepingYouAwake |
|---|---|---|
| For | Triggers for apps, screens, power, Wi-Fi, time, downloads; battery limit | One click, MIT, tiny |
| Against | Many menus; lid closed needs an extra script | No triggers, not with the lid closed |

## What we build
1. On or off, for 15 minutes, 1, 2, 5 hours, until a time, or until turned off.
2. Screen may sleep or not.
3. Rules: while an app is running, while an external screen is connected, while on the charger, while a file in Downloads
   is still growing.
4. Stops below a battery level (20 % at first, only without the charger) and when macOS reports critical heat. The level
   below that is normal during long builds, which are a main reason to stay awake.
5. Later, as its own step: awake with the lid closed.

Left out: moving the pointer, Wi-Fi and VPN triggers (Wi-Fi names need the location permission).

## Settings
| Setting | Start value |
|---|---|
| Usual length | 1 hour |
| Keep the screen on | On |
| Stop when the battery is below | 20 %, or Off |
| Rules | None |
| Sign in the menu bar icon | On |
| Shortcut | None |

## How it works
- `IOPMAssertionCreateWithName`, checked on this Mac: no permission. macOS drops it by itself if Snugbar crashes.
- Rules use notices from `NSWorkspace`, screen changes and power changes. Downloads: a folder watcher, on only with that rule.
- Lid closed: `pmset disablesleep` needs the administrator password and stays set after a crash. So: always with a time
  limit, undone at the next start and at quit, a warning about heat, and stop on low battery.
- **Off:** the assertion is released, no listeners.

## State, 2026-12-24
Steps 1, 2, 3 and 5 are built, together with the tool foundation. Rules (step 4) are next. Lid closed (step 6) waits for a
separate yes.

- The menu offers every length. The button, the shortcut and trackpad buttons use the usual length.
- The end is a moment on the clock. It is checked again after sleep and after the clock is changed.
- macOS also gets the end time plus 30 seconds, in case Snugbar hangs.
- Being awake is never saved: after a restart of Snugbar the Mac sleeps as usual.
- Tested: 100 times on and off with real requests to macOS leaves none behind and frees the tool and its shortcut.
- Not measured yet: memory and wake-ups in the running app.

## Steps
1. `AwakeRules` in the core: end time, battery, which rule wins. 2. Assertion and menu line. 3. Settings page.
4. Rules. 5. Zone action and shortcut. 6. Lid closed, only after a separate yes.

## Tests
End time after sleep and clock change; battery limit; two rules at once; assertion gone after stop (`pmset -g assertions`).

## Hands-on check
- [ ] The screen stays on for the chosen time, then sleeps as usual
- [ ] Unplugging with a low battery ends it
- [ ] A rule for an app starts and ends with the app
- [ ] After "Force Quit" of Snugbar the Mac can sleep again

## Decision
Is lid closed wanted? It is the most asked for part and the only one that can overheat a Mac in a bag.
