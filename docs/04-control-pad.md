# 04: Control pad and always on

**Goal:** a layout with sliders or buttons around a normal trackpad, which can work without holding the key.

## Layout
- A second layout style next to the grid. Both keep their setup when the user switches between them.
- Four places: top, bottom, left and right. Each is a slider, 1 to 4 buttons, or off. The middle is always trackpad.
- A slider changes screen brightness, keyboard light, volume or media time. Up and right mean more.
- Buttons work like zones: any action, name and icon. Wide buttons work at the top and bottom only.
- Sliders are 12 to 13 mm deep and buttons 17 to 20 mm. A place that is off belongs to the trackpad.
- Top and bottom reach from side to side. Left and right fill the space between them.
- By default: media buttons on top, brightness on the left, volume on the right, bottom off.
- Changing a place keeps its other setup, so switching back loses nothing. The layout's 16 zones belong to the places
  in fours: top, bottom, left, right.
- New users get it as their first layout. An older settings file gets it once, at the end.

## Rules for a finger (`PadMachine`)
| It lands on | Then | Result |
|---|---|---|
| Trackpad | anything | The whole trackpad is normal until every finger lifts |
| Button | lifts | The action runs |
| Button | moves over 6 mm, or rests over 0.8 s | It steers the pointer; nothing runs |
| Skip button on a media slider | lifts | It skips |
| Slider | moves over 6 mm along it | It slides: 20 steps along the whole edge, 200 for media time |
| Slider, while sliding | moves about 10 mm past it and holds 0.6 s | The slide is cancelled |
| Slider | moves over 6 mm across it, or rests over 0.8 s | It steers the pointer |
| Any | a second finger lands | Normal trackpad when always on, layout swipe while the key is held |
| Any, within 0.5 s of typing | anything | Normal trackpad |

## Cancelling a slide
- Works on every slider, also on the edges of a grid. The middle of the pad shows how while a finger slides, a ring
  that closes while it holds, and then that it is cancelled.
- Volume, mute, screen brightness and keyboard light go back to exactly what they were. When a Mac can't set a level
  directly, Snugbar presses the opposite keys instead, which can be off by a step at the lowest or highest level.
- Nothing changes while the finger is in the middle. Going back to the edge in time continues the slide. Lifting before
  the 0.6 s keeps the change.

## Media time
- Works with any app that shows up in macOS's Now Playing, such as Music, Spotify and most browser videos.
- A full slide moves 10 minutes, or through the whole thing when it is shorter.
- The slider shows the new time. The jump happens when the finger lifts, so a video doesn't load every place on the
  way. Cancelling a slide, or a second finger, leaves the media where it was.
- Optional buttons at both ends go back or forward 5 or 10 seconds, off by default. At a side, forward is on top. Quick
  taps add up. Sliding from a button still slides. They belong to control pads, not to the edge sliders of a grid.
- Reads the position and length only, when the pad with this slider appears or a slide or skip starts. Never the
  title.
- Nothing playing, or a live stream without a length: it shows –:–– and does nothing.

## Always on
- Off until the user turns it on, for one control pad at a time. A grid can't be always on, because it would leave no
  normal trackpad. Holding the key still opens the other layouts.
- "Go to layout" moves to another control pad until Snugbar restarts. To a grid it only beeps.
- The pad appears for a moment after a button or slide, unless the pad is set to show nothing.
- Pauses during sleep, on the lock screen and when another user is active. Starts again 1.5 s after waking.
- A connected or removed trackpad restarts the reading.

## Pointer safety
- The event tap is on only while a finger is on a button or slider, and 0.4 s after a tap, because with tap to click
  macOS sends the click after the finger lifts.
- A timer checks a busy finger four times a second. It lets go after the 0.8 s rest limit, or when the trackpad has
  been silent for 0.5 s.

## Research, 2026-12-24
- Similar apps with always-on edges exist (SlideSense, Edge, Padrail, MacFader and others). They guard against
  palms, typing and several fingers, and SlideSense restarts the trackpad 1.5 s after waking.
- Reading touches all the time cost 0.08 s of CPU in 25 s of use on the owner's Mac.
- Volume is read with CoreAudio and brightness with the private DisplayServices framework, loaded at run time.
  Without it the slider still works and shows no level.

- Media, macOS 27.2: an app may ask for a jump (`MRMediaRemoteSetElapsedTime`) but, since macOS 15.4, may not read the
  position. Apple's own programs may, so a short script in `/usr/bin/osascript` reads it in about 0.1 s. The
  mediaremote-adapter project does the same through `/usr/bin/perl`. EdgePad presses the arrow keys instead, which only
  reaches the app in front.
- Checked with a silent test player: a jump of 20 steps in 10 minutes of audio arrived as exactly 60 s.
- Keyboard light uses the same keys as old Mac keyboards (16 steps). Its level comes from the private CoreBrightness
  framework.

## Known limits
- Media time depends on private parts of macOS. If Apple closes them, the slider stops working and the rest goes on.
- Some players ignore jumps, for example during adverts.
- Three fingers and more still belong to macOS.
- A palm that taps the top or slides along a side quickly can still trigger it.
- Tap to click is off on the owner's Mac, so the late click was only checked with automatic tests.

## Hands-on check
- [ ] Each place works as a slider, as buttons and off
- [ ] Media time jumps in a browser video and in a music app
- [ ] Skip buttons go back and forward, and three quick taps add up
- [ ] Moving to the middle and holding cancels volume, both lights and media time
- [ ] A quick, crooked slide doesn't stop by accident
- [ ] Keyboard light changes in a dark room
- [ ] Buttons and both sliders work without the key, and while holding it
- [ ] Starting in the middle and moving over a button or slider does nothing special
- [ ] Moving off a button steers the pointer
- [ ] Two-finger scrolling, right click and dragging work everywhere
- [ ] Typing for a few minutes triggers nothing
- [ ] Works after sleep and after unlocking, and does nothing on the lock screen
- [ ] With tap to click on, a tapped button doesn't also click
- [ ] A mouse keeps working while a hand rests on the trackpad
- [ ] Holding the key opens the other layouts, and always on returns afterwards
