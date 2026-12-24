# HoldPad design

**Status:** version 1

## What it is

A free Mac menu bar app. While you hold a key, the trackpad becomes a control pad: sliders down the sides, buttons along the top, and a drawing area in the middle. Let go and it is a normal trackpad again.

It is a public project that anyone can clone, build and change. Several open-source apps already put sliders on the trackpad's edges. Doing it behind a held key, together with buttons and drawn shapes, is the part this project adds.

## Goals

- Nothing happens unless the key is held.
- One command builds it from a fresh clone, with no third-party packages.
- Settings live in one readable file that people can edit and share.
- A drawing that doesn't clearly match a shape does nothing.

## Not in version 1

- Different layouts for different apps
- A settings window for everything (only shapes have one)
- The bottom edge, and gestures with two or more fingers
- Downloads signed by a paid Apple developer account

## Rules

| Situation | What happens |
|---|---|
| One finger lands on the left or right 10% | That side's slider follows it |
| One finger taps the top 22% | That button's action runs when the finger lifts |
| One finger draws in the middle | The shape is matched when the finger lifts or the key is released |
| One finger taps the middle without moving | A normal click |
| A second finger lands | HoldPad drops what it was doing, and macOS gets the gesture |
| A finger was already resting when the key went down | It can slide or draw, but it can't press a button |
| The hold key is an ordinary key | It opens the pad after 0.3 seconds. A quick tap, or another key pressed meanwhile, types it as usual |
| Another modifier is already down | HoldPad stays out of the way, so ordinary shortcuts still work |

## Approaches considered

| Approach | For | Against |
|---|---|---|
| **Native Swift app (chosen)** | Direct access to touches, pointer and menu bar; small and fast | Needs a Mac to build |
| Python with PyObjC | Easier for some contributors | Every user needs a Python setup, and it adds delay between finger and pointer |
| Fork an existing edge-slider app | Sliders for free | Those apps are built around always-on edges, so the held key would fight their design |

## How it fits together

| Part | Job |
|---|---|
| `CTrackpad` | Reads finger positions and sets brightness through private Apple frameworks |
| `HoldPadCore` | Decides what each touch means. No Mac-only code, fully unit tested |
| `HoldPad` | Menu bar, held key, pointer, actions, on-screen pad, shapes window |

The pointer is only intercepted while the key is held. The rest of the time, pointer movement never passes through HoldPad.

## Matching shapes

A stroke is reduced to 48 evenly spaced points, then centred and scaled. It is compared with each taught drawing by position (40%) and by direction of travel (60%), allowing up to 20° of tilt. Loops can start anywhere and go either way round.

A match needs a score of at least 0.88 and a lead of at least 0.01 over the next shape. Those numbers came from simulated drawings of 19 shapes, not from real fingers, so expect to tune them.

## Risks

- `MultitouchSupport` and `DisplayServices` are private Apple frameworks. A macOS update can change or remove them, and the App Store doesn't accept apps that use them.
- macOS ties Accessibility access to the app's signature. A build without a certificate gets a new signature each time, so `make-certificate.sh` makes one for the Mac it runs on.
