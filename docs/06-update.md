# Update in place

macOS can't change the code of a running app, so an update always restarts Snugbar. It does that by itself.

## How it works
1. The user opens the new version while the old one runs, or chooses it under Settings > General > Update Snugbar.
2. The new version checks that it has the same bundle ID and meets the signing requirement of the old one. It copies itself to the disk
   of the old one and checks the copy again. Until here nothing has changed.
3. The old one quits as usual and saves everything. It leaves a small file with what was going on.
4. Both change places in one step (`RENAME_SWAP`), and the new one starts from the same place.
5. If it doesn't start, or ends within three seconds, both change back and the old one starts again.

## What goes on
Keep awake, the timers of the Dock and the notch, a muted microphone, and the settings window if it was open. The Mac's Dock stays
hidden. If the new version never comes, the guard process gives that Dock back after 25 seconds.

## Limits
- A copy that is signed ad hoc has no maker to compare, so it can only be replaced in Finder. This includes `build-app.sh release`
  until there is a Developer ID.
- Nothing looks for new versions or downloads them.
- What a tool window shows, such as a finished scan, is not kept.
