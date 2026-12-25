# Tool 12: Folder rules (like Hazel)

**Job:** Downloads tidies itself.

| | Hazel | macOS Shortcuts |
|---|---|---|
| For | About 20 conditions, about 25 actions, reads text in PDFs, revert | Built in |
| Against | $42; each rule stands alone and the first that fits wins; hard to see why something happened | Slow to build for this |

## State, 2026-12-25
A first version is built: steps 1 to 8. Files: `FileRules` in the core, `RuleFiles` (reads, moves and undoes), `FolderRules` (the tool),
`RulesView` (list, editor, diary).
- A rule is done once with each file, known by the number of the file on its disk. Undo keeps it from being taken again.
- To another disk a file is copied, and the old one goes to the Trash when the copy is complete.
- A target folder that is missing is never made: it may be on a disk that isn't connected. The rule fails and says so.
- All rules that fit run one after another, until the file has left the folder.
- A rule from a newer version that isn't understood is left out, never run with fewer conditions.

Open: a week on a copy of Downloads; "Copy to" on another disk can't be undone when `SafePaths` doesn't allow that place.

## What we build
**Conditions** (all or any): name, ending, kind, size, added, changed, opened, downloaded from, tag, text inside.
**Actions:** move, copy, rename, put into a folder by date or kind, tag, Trash, unpack (tool 11), run an Apple Shortcut, tell me.
**Around it, where others are weak:**
1. **See it first:** a new rule shows which files it would take now. It can't be turned on before this was seen.
2. **Undo** per run and per file.
3. **A diary:** what happened to which file, by which rule.
4. Ready-made rules: installers to the Trash after 30 days, screenshots to a folder, pictures by month.
5. A brake: a rule that would touch more than 100 files at once stops and asks.

Left out: shell and AppleScript actions (project rule), upload to servers, two-way sync. Emptying the Trash by age: later.

## Settings
| Setting | Start value |
|---|---|
| Folders and their rules | None |
| Wait before acting | 1 minute after the last change |
| Stop and ask from | 100 files |
| Keep the diary for | 30 days |
| Pause everything | Off |

## How it works
- FSEvents per folder. Nothing runs until something changes. Age rules use one planned wake-up for the next due file.
- A file still being written is left alone: ending `.download`, `.crdownload`, `.part`, or size still changing.
- **No loops:** a file moved by a rule is remembered, and a rule that would move into a watched folder with a rule back is refused.
- Same name at the target: add a number. Never overwrite.
- Text inside uses the existing `WordReader`, on this Mac only, and only if a rule asks for it.
- Moves go through `RuleFiles`, deleting through `RemovedFiles`. Protected folders can't be chosen.
- macOS asks for Downloads, Desktop and Documents by itself, once each, when the user adds the folder.
- The diary holds file names: only on this Mac, never in the system log. **Off:** no watchers; rules are kept.

## State of a file
```mermaid
stateDiagram-v2
  [*] --> Waiting: changed
  Waiting --> Waiting: still changing
  Waiting --> Matched: quiet, a rule fits
  Waiting --> [*]: no rule fits
  Matched --> Done: all actions worked
  Matched --> Failed: one failed, the rest stop
  Done --> Undone: undo
  Failed --> Undone: undo of the finished part
```

## Steps
1. `RuleMatcher` in the core, pure. 2. Actions with undo. 3. Preview. 4. Editor. 5. Watcher. 6. Diary. 7. Text inside. 8. Ready-made rules.

## Tests
Every arrow above; loops of two and three folders; name conflicts; another disk; no permission; quit in the middle of a move.

## Hands-on check
- [ ] A week on a copy of Downloads, then on the real one
- [ ] A big download isn't touched before it is complete
- [ ] Undo after a rule that was wrong
