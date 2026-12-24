# Contributing

Bug reports, ideas and pull requests are welcome.

## Build and test

```sh
./scripts/build.sh      # builds build/HoldPad.app
swift test              # runs the unit tests (needs Xcode, not just the command line tools)
```

Run `./scripts/make-certificate.sh` once, so macOS keeps Accessibility access between builds. To use a certificate of your own, set `HOLDPAD_SIGN_IDENTITY` to its name.

## Where things go

- Decisions belong in `HoldPadCore`, with a test. It must not import AppKit.
- Anything that talks to macOS belongs in `HoldPad`.
- Don't use `@State` or other SwiftUI macros. They need the full Xcode, and the app should build with the command line tools alone.
- Please don't add packages. A fresh clone should build with nothing else to download.

## Ideas for a first change

- Different buttons and shapes for different apps
- A slider along the bottom edge
- Brightness for external screens
- Tuning the shape matching with real drawings

## Reporting a bug

Include your macOS version, your Mac or trackpad model, and what you did, expected and saw.
