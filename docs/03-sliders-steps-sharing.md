# 03: Sliders, several actions, wide zones, sharing, Magic Trackpad

## Edge sliders
- The left and right edge can each change volume or brightness. Both are off at first.
- A slide starts when a finger lands within about 7 mm of the edge and moves about 6 mm up or down there. Then each
  4 mm is one step. A finger that comes from the middle never starts a slide, and a tap still runs the zone.
- Steps press the volume and brightness keys, so macOS shows its own indicator.

## Several actions
- 1 to 10 steps, run in order with a short pause. A step can be anything except "Go to layout" and another list.
- An app counts as done when macOS reports it open. A failed step stops the rest.

## Wide zones
- A zone covers 1 to 4 columns, never past the right edge. `PadShape` decides: zones further left win.
- Covered zones are hidden, not deleted. The width moves along when zones are swapped.

## Import and export
- One layout or all of them, as a JSON file (`LayoutFile`). Settings such as the activation key are not included.
- Export writes the home folder as `~` and Apple Shortcuts by name, so the file works on another Mac.
- Import gives new identifiers, keeps links between layouts in the file, and drops everything that isn't valid. It
  refuses files over 1 MB, other formats, newer versions, and more layouts than there is room for.
- Every action is listed with its real target before anything is added. Undo removes an import.
- Apps linked to one of the user's layouts stay there.

## Magic Trackpad
- All connected trackpads are read during a hold. The first one touched is in control until its last finger lifts
  (`DeviceFilter`).
- Devices that are taller than wide (Magic Mouse) or very thin (Touch Bar) are ignored.
- Connecting or removing one is noticed at the next hold.

## Known limits
- Wide zones can't be taller than one row.
- Magic Trackpad support has not been tried on a real one.

## Hands-on check
- [ ] Sliding on each edge changes volume and brightness smoothly; tapping there still presses the button
- [ ] The pointer stays still during a slide
- [ ] A button opens three apps; its steps can be reordered and removed
- [ ] An app step followed by a shortcut step presses it in that app
- [ ] A wide button works across its whole width, and going back to 1 brings the hidden buttons back
- [ ] Export one and all layouts, import them again, and undo
- [ ] A file that isn't a layout shows a clear message
- [ ] A Magic Trackpad works, also when connected while Snugbar runs, and a Magic Mouse is ignored
