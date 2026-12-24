# Tool 10: Background items (like LaunchControl)

**Job:** what starts by itself on my Mac, from whom, and how do I stop it?

| | LaunchControl | System Settings |
|---|---|---|
| For | Everything, editor, finds faults, log viewer | Built in, a simple switch |
| Against | For experts | No reasons, no broken ones, often only a company name |

## What we build
1. A list with app name and icon, not `com.vendor.agent.plist`: running, waiting, off, broken.
2. Broken ones on top: the program is missing, wrong owner, stops again and again.
3. Turn off and on, start, stop, show the file, show the log.
4. Leftovers of removed apps, with the finder of tool 7.
5. New since last time: a message when something adds itself.
6. Later: create a simple job ("run this program every day at 9") from a form.

Left out: an XML editor, Apple's own items (sealed; shown only with "Show Apple's").

## Settings
| Setting | Start value |
|---|---|
| Tell me about new items | On |
| Show Apple's items | Off |
| Show technical names | Off |

## How it works
- Read the property lists in the three launch folders; state from `launchctl print`. This text is not a fixed format, so a
  line that can't be read shows "unknown", never a guess.
- `launchctl disable` and `bootout` for the user's own items need no password. System items: password by macOS.
- Turning off is always first. Deleting the file goes through `SafeDelete` and is only offered when the program is gone.
- Items registered by modern apps live in a macOS database that can't be changed from outside. They are listed as far as readable
  with a button to System Settings.
- New items: FSEvents on the three folders. **Off:** no watcher.

## Steps
1. `LaunchJob` in the core: reading, status, faults. 2. List. 3. On and off. 4. System items. 5. New items. 6. Form.

## Tests
Invented property lists: broken, binary, huge, missing keys, odd characters. Names are always separate arguments.

## Hands-on check
- [ ] The list agrees with LaunchControl on this Mac
- [ ] An item turned off stays off after a restart
- [ ] An installer that adds an item causes one message

## State, 2026-12-25
Built: steps 1 to 3 and 5. The list of the owner's Mac (25 items) loads in 0.1 second.
Different from the plan: items for the whole Mac are shown but not changed, so no password is ever asked. An item can be removed only
when it is the user's own and its program is gone or its file is damaged.
Found on the way: waiting for a command line tool could hang for good. Fixed in `CommandTool`, with a test.
Not built: start and stop by hand, the form for simple jobs, leftovers through the finder of tool 7.
Not tested by hand: turning a real item off and on.
