# Snugbar

Turn your Mac's trackpad into a grid of buttons. Hold **Right ⌘**, touch a zone, lift your finger, and its action runs.
Let go of the key and the trackpad is a trackpad again.

![The pad on screen, with twelve zones and one highlighted](.github/images/pad.png)

## What it does
- **Buttons you choose:** open apps, files and websites, press keyboard shortcuts, control music, volume and
  brightness, open Mission Control, or run an Apple Shortcut.
- **Control pad:** a normal trackpad with a slider or buttons at the top, bottom, left and right. Sliders change screen
  brightness, keyboard light, volume or the time in a song or video,
  with optional 5 or 10 second skip buttons. Turn on **Always on** and it works without holding
  a key.
- **Several actions at once:** one button can open three apps, or open an app and then press a shortcut.
- **Edge sliders:** slide a finger along the left or right edge of a button grid for the same things.
- **Several layouts:** swipe with two fingers while holding the key to change layout.
- **A layout per app:** link a layout to Safari or Figma and it opens first there.
- **Your shape:** three grid sizes, and buttons up to four columns wide.
- **Share layouts:** export them to a file, and see what a file does before you import it.
- **Stays out of the way:** the pointer stays still while you choose, and normal shortcuts with the key still work.
- **Private:** no account, no tracking. It uses the internet only to look for a new version, and only if you turn that on. See [PRIVACY.md](PRIVACY.md).

![The control pad, with the volume slider in use](.github/images/control-pad.png)

![The layout editor](.github/images/layouts.png)

## Requirements
- macOS 14 or later. It has been used on macOS 27.2.1 with Apple silicon; other versions and Intel are untested.
- A MacBook's built-in trackpad, or a Magic Trackpad (new, and not yet tested on a real one)

## Install
### Download
1. Download the zip from this repository's **Releases** page, open it, and move Snugbar to Applications.
2. Open Snugbar. macOS will block it, because the project doesn't pay for Apple's notarization.
3. If you trust it, go to **System Settings > Privacy & Security**, scroll down and choose **Open Anyway**.

After an update, macOS may ask for the permission below again. If Snugbar is already in that list but doesn't work,
remove it there and add it again.

### Build it yourself
You need Xcode with Swift 6 or later. Download or clone this repository, then run in its folder:
```sh
scripts/build-app.sh prod
open build/Snugbar.app
```
Signing in to Xcode with a free Apple Account and creating a certificate there (Settings > Accounts) lets macOS remember
the permission between builds.

## The permission
Snugbar asks for Accessibility, which newer macOS versions call "Device Control and Data Access" or "System & App
Protection Override". It needs it to hold the pointer still, stop accidental clicks and press shortcuts for you.

## Good to know
- Snugbar reads the trackpad through a private Apple framework, so a macOS update can break it. It is also why Snugbar
  can't be in the Mac App Store.
- Trackpad gestures with three or more fingers still belong to macOS.

## Contributing
See [CONTRIBUTING.md](CONTRIBUTING.md). To report a security problem, see [SECURITY.md](SECURITY.md).

## License
[GPL-3.0](LICENSE). You may use, change and share Snugbar. If you share a changed version, share its source code under
the same license.
