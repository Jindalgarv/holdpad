<p align="center">
  <img src="docs/icon.png" width="128" alt="">
</p>

<h1 align="center">HoldPad</h1>

<p align="center">
  <strong>Hold a key and your Mac's trackpad becomes a control pad.</strong><br>
  Slide for volume, tap for the next song, draw a circle for a screenshot.<br>
  Let go and it's a trackpad again.
</p>

<p align="center">
  <a href="https://github.com/jindalgarv/holdpad/actions/workflows/ci.yml"><img src="https://github.com/jindalgarv/holdpad/actions/workflows/ci.yml/badge.svg" alt="Build and test"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-333" alt="macOS 14 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-f5a623" alt="MIT licence"></a>
</p>

<p align="center">
  <img src="docs/pad.svg" width="560" alt="The pad: three media buttons along the top, a brightness slider on the left, and a finger sliding the volume on the right, with 62% shown in the middle">
</p>

## What you can do

Hold **right ⌥** and use one finger:

| Where | What happens |
|---|---|
| **Left edge** | Slide to change the brightness |
| **Right edge** | Slide to change the volume |
| **Top** | Tap for previous, play/pause or next |
| **Middle** | Draw a shape to run an action. A circle takes a screenshot and a Z undoes |

- **See what's playing.** The pad shows the title, artist and cover of the current song or video, even when it's paused.
- **Teach it your own shapes.** Each one can press a shortcut, open an app, file or website, or run an Apple Shortcut.
- **Pick your own key.** Use any modifier, or a long press of an ordinary key such as Space.
- **Nothing in the way.** Until you hold the key, your trackpad works exactly as before.
- **Private.** No accounts, no tracking and no network code.

## Install

You need macOS 14 or later and Apple's command line tools (`xcode-select --install`). You don't need the full Xcode.

```sh
git clone https://github.com/jindalgarv/holdpad.git
cd holdpad
./scripts/make-certificate.sh
./scripts/build.sh --install
```

1. If macOS asks whether `codesign` may use a key, enter your Mac password and choose **Always Allow**.
2. HoldPad appears in the menu bar and asks for **Accessibility** access. Turn it on in System Settings → Privacy & Security → Accessibility. HoldPad needs it to notice the held key, keep the pointer still and press shortcuts for you.
3. Hold right ⌥ and slide a finger up the right edge.

**To update,** run `git pull` and then `./scripts/build.sh --install`.

**To remove it,** quit HoldPad and delete it from Applications. Your settings are in `~/.config/holdpad`, and the signing certificate is in Keychain Access as “HoldPad Local Signing”.

<details>
<summary>What does <code>make-certificate.sh</code> do?</summary>

macOS remembers permissions by an app's signature. Without a certificate, each build has a new signature, so you'd have to allow HoldPad again after every update. The script makes a certificate on your Mac and keeps it in your login keychain. It's optional, and you only run it once.

</details>

## Choose the key

Open **Hold Key** from the menu bar icon and pick a modifier, or choose **Other Key…** and press the key you want.

A modifier opens the pad at once. An ordinary key opens it after a 0.3 second press, and a quick tap still types it. Two things to know about ordinary keys:

- Holding the key no longer repeats it, so avoid Delete and the arrow keys.
- HoldPad has to check every key press to spot yours. It never stores or sends them.

Caps Lock can't be used, because macOS doesn't report when it's held.

## Teach it a shape

1. Choose **Shapes…** from the menu bar icon.
2. Name the shape and pick what it does.
3. Click **Draw It**, then hold your key and draw the shape three times.

A shape can press a keyboard shortcut, open an app, file or website, run an Apple Shortcut, or control media. If a drawing doesn't clearly match, nothing happens.

## Change the settings

Everything is in `~/.config/holdpad/settings.json`. Choose **Open Settings File** from the menu to edit it. Changes apply when you open the menu or press a modifier key. If there's a mistake in the file, the menu says what it is and your last good settings stay in use.

```json
{
  "holdKey": "rightOption",
  "leftEdge": "brightness",
  "rightEdge": "volume",
  "showOverlay": true,
  "buttons": [
    { "title": "Play", "symbol": "playpause.fill", "action": { "type": "media", "value": "playPause" } },
    { "title": "Notes", "action": { "type": "open", "value": "Notes" } }
  ]
}
```

| Setting | Values |
|---|---|
| `holdKey` | `rightOption`, `leftOption`, `rightCommand`, `leftCommand`, `rightControl`, `leftControl`, `rightShift`, `leftShift`, `fn`, or an ordinary key such as `space` or `f5` |
| `leftEdge`, `rightEdge` | `brightness`, `volume`, `off` |
| `showOverlay` | `true` or `false` |
| `showNowPlaying` | `true` or `false` |
| `buttons` | Up to 8. `symbol` is an [SF Symbols](https://developer.apple.com/sf-symbols/) name and is optional |

| Action type | Value |
|---|---|
| `media` | `playPause`, `next`, `previous`, `mute` |
| `keys` | A shortcut, such as `cmd+shift+4` |
| `open` | An app's name, a file or folder path, or a web address |
| `shortcut` | The name of a shortcut in Apple's Shortcuts app |

Read a settings file before you use someone else's. Its actions can open files and press keys on your Mac.

## If something doesn't work

| Problem | Try this |
|---|---|
| The pad doesn't open | Open the menu bar icon. The top line says what's missing |
| Access is on, but it still doesn't open | Remove HoldPad from the Accessibility list, add it again and reopen the app |
| It stopped after connecting a Magic Trackpad | Choose **Reconnect Trackpad** from the menu |
| A song shows no cover | Some apps don't share it with macOS |
| My settings aren't used | Open the menu. If the file has a mistake, it says where |

## Good to know

- **It relies on private Apple frameworks.** macOS has no public way to read finger positions in the background, so an update could break HoldPad. It also can't go on the App Store.
- **What's playing comes through Apple's `osascript`.** Since macOS 15.4, only Apple's own programs can read it directly. This also uses a private framework, so an update could stop it. The pad then shows no track, and everything else still works.
- **Some apps don't share album art**, so the pad shows only the title.
- **Squares and circles look alike to it.** Pick shapes that differ clearly.
- **Brightness works on the built-in screen only.**
- **Two or more fingers always belong to macOS**, even with the key held.

## How it works

| Folder | What's inside |
|---|---|
| `Sources/CTrackpad` | A small C bridge that reads finger positions and sets brightness |
| `Sources/HoldPadCore` | Every decision: zones, sliders, shape matching, settings. Has unit tests |
| `Sources/HoldPad` | The menu bar app |

[docs/design.md](docs/design.md) explains the choices. [CONTRIBUTING.md](CONTRIBUTING.md) has ideas for a first change.

## Thanks

[Ledge](https://github.com/CTAGRAM/ledge), [TrackEdge](https://github.com/apurv-1/trackedge), [Kinara](https://github.com/0x1p0/kinara) and [OpenMultitouchSupport](https://github.com/Kyome22/OpenMultitouchSupport) showed how to read the trackpad and hold the pointer still. [YohakuCompanion](https://github.com/Innei/YohakuCompanion) (MIT) showed how to ask for album art from a script. The shape matching builds on the ideas in the [$1](https://depts.washington.edu/acelab/proj/dollar/index.html) and Protractor recognizers.

## Licence

[MIT](LICENSE)
