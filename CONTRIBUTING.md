# Contributing

Thank you for helping. For anything bigger than a small fix, open an issue first so we can agree on it.

1. Read `docs/00-plan.md` for the plan and `CLAUDE.md` for the layout of the code and the rules it must keep.
2. Put rules in `ZonePadCore` with a test. It has no AppKit, so it is quick to test.
3. Run `scripts/check.sh`. It checks formatting, builds without warnings and runs the tests.
4. Try the change with `scripts/build-app.sh dev`. The dev app has its own permission and settings. Quit any other
   ZonePad first, or both will react.
5. Update the document in `docs/` if behaviour changed.

A stuck pointer is the worst bug ZonePad can have. Please test changes to `PointerGuard` and `HoldKeyMonitor` by hand,
including sleep and quitting during a hold.

There are no third-party dependencies, and we'd like to keep it that way.

Contributions are accepted under the project's license, GPL-3.0.
