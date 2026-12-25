# Security

Snugbar holds a powerful macOS permission, so security reports matter.

Please don't open a public issue. Use **Report a vulnerability** in this repository's **Security** tab. Include the macOS
version, the Snugbar version and the steps. Only the latest version gets fixes.

By design, Snugbar:
- has no action that runs a script or a command line
- shows every action in a layout file before importing it
- opens only `http`, `https` and email links, and shows copied apps and scripts in Finder instead of starting them
- uses the network only to ask GitHub for the number of the latest release, if you turn that on or click Check now, and for torrents that
  you add. Torrents run in a separate process, and every loaded file gets the quarantine mark of macOS
- has one helper with system rights, only if you turn on **Stay awake with the lid closed** and allow it in System Settings. It can only
  turn sleep off and on, and accepts only a Snugbar with the same signature
- turns off its pointer control when you release the key, or up to three seconds later if a scroll is still gliding
- with Always on, controls the pointer only while one finger is on a button or slider, and pauses on the lock screen
