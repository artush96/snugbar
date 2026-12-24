# Tool 4: Mirror (like Hand Mirror)

**Job:** a two-second look at myself before a call.

| | Hand Mirror | Notch apps with a mirror |
|---|---|---|
| For | One click, opens from the notch, microphone check | No extra app |
| Against | Useful extras cost money | Come with much more than a mirror |

## What we build
1. Opens from the menu, a shortcut, a trackpad button, and later the notch.
2. Closes on Esc, on a click outside, or after a time. Can be pinned as a floating window.
3. Mirrored like a real mirror, or as others see me. Choose the camera. Zoom.
4. Shapes: rounded, circle. Size by dragging.
5. A small level of the microphone, off at first, because it needs the microphone permission.

Left out: photos, effects, drawing. macOS has these.

## Settings
| Setting | Start value |
|---|---|
| Camera | Automatic |
| Mirrored | On |
| Shape, size | Rounded, medium |
| Close by itself | After 30 seconds, or never |
| Open below | Menu bar icon, notch, or last place |
| Shortcut | None |

## How it works
- `AVCaptureSession` with a preview layer only. No picture is stored or read by us.
- The session exists only while the window is open. The camera light must go off within 1 second.
- The camera permission is asked when the mirror opens for the first time. Needs a usage text in Info.plist and the
  camera entitlement in the signature.
- **Off:** nothing exists.

## States
Asking for access; access refused, with a button to System Settings; no camera; camera used by an iPhone that left; lid closed.

## State, 2026-12-24
Built: window below the menu bar in the middle, menu line, shortcut, trackpad action, pin, choice of camera, real mirror or
as others see you, two shapes, three sizes, closing by itself.

- macOS is asked for the camera before the window opens.
- Not built: zoom, size by dragging, microphone level, opening at the last place.
- Not tested: a real camera. The owner has to try it, because it needs the permission.

## Steps
1. Window and session. 2. Permission states. 3. Settings. 4. Shortcut and zone action. 5. Pinned window.

## Hands-on check
- [ ] Opens in under a second, light off after closing
- [ ] Works during a video call
- [ ] iPhone as camera appears and disappears without a crash
