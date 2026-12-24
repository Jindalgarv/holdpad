#!/bin/bash
# Builds build/HoldPad.app.
#   ./scripts/build.sh            build only
#   ./scripts/build.sh --install  build, copy to /Applications and open it
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$(uname)" != "Darwin" ]; then
    echo "HoldPad only builds on a Mac." >&2
    exit 1
fi
if ! xcrun --find swift >/dev/null 2>&1; then
    echo "Apple's developer tools are missing. Install them with: xcode-select --install" >&2
    exit 1
fi

APP="build/HoldPad.app"
swift build -c release --product HoldPad
BINARY="$(swift build -c release --show-bin-path)/HoldPad"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/HoldPad"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Leftover Finder details on copied files would make signing fail.
xattr -cr "$APP"

# Sign with the certificate from make-certificate.sh if there is one, so Accessibility access lasts.
# Otherwise "-" signs without one, and macOS treats every build as a new app.
IDENTITY="${HOLDPAD_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
    IDENTITY="$(security find-identity -p codesigning | awk '/"HoldPad Local Signing"/ { print $2; exit }')"
fi
if [ -z "$IDENTITY" ]; then
    IDENTITY="-"
    echo "Tip: run scripts/make-certificate.sh once to keep Accessibility access between builds."
fi
codesign --force --sign "$IDENTITY" "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    # What macOS checks before it honours Accessibility access.
    OLD="$(codesign -d -r- /Applications/HoldPad.app 2>/dev/null || true)"
    NEW="$(codesign -d -r- "$APP" 2>/dev/null || true)"
    pkill -x HoldPad 2>/dev/null || true
    if [ -n "$OLD" ] && [ "$OLD" != "$NEW" ]; then
        # The old permission no longer applies but still looks switched on. Clear it, so macOS asks again.
        tccutil reset Accessibility io.github.holdpad.HoldPad >/dev/null || true
        echo "The signature changed, so macOS will ask for Accessibility access again."
    fi
    rm -rf "/Applications/HoldPad.app"
    cp -R "$APP" "/Applications/HoldPad.app"
    open "/Applications/HoldPad.app"
    echo "Installed and opened /Applications/HoldPad.app"
fi
