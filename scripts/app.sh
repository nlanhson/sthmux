#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
HOMEAPP="$HOME/Applications/sthmux.app"
./scripts/engine.sh
MODE="${MODE:-release}"
swift build -c "$MODE"
BIN="$(swift build -c "$MODE" --show-bin-path)"
APP=.build/app/sthmux.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/sthmux.conf "$APP/Contents/Resources/"
cp LICENSE NOTICES.md "$APP/Contents/Resources/"
cp -R Resources/licenses "$APP/Contents/Resources/"
cp "$BIN/sthmux" "$APP/Contents/MacOS/"
cp -R Vendor/share/ghostty Vendor/share/terminfo "$APP/Contents/Resources/"
[ ! -d Resources/shell ] || cp -R Resources/shell "$APP/Contents/Resources/"
[ ! -d Resources/bin ] || cp -R Resources/bin "$APP/Contents/Resources/"
[ ! -f "$BIN/sthmux-hook" ] || cp "$BIN/sthmux-hook" "$APP/Contents/Resources/bin/"
[ ! -f Resources/AppIcon.icns ] || cp Resources/AppIcon.icns "$APP/Contents/Resources/"
if [ "$MODE" = release ]; then
  strip -Sx "$APP/Contents/MacOS/sthmux"
  [ ! -f "$APP/Contents/Resources/bin/sthmux-hook" ] || strip -Sx "$APP/Contents/Resources/bin/sthmux-hook"
fi
[ ! -f "$APP/Contents/Resources/bin/sthmux-hook" ] || codesign --force -s - "$APP/Contents/Resources/bin/sthmux-hook"
codesign --force -s - "$APP"
du -sh "$APP"
if [ "${1:-}" = zip ]; then
  ZIP=".build/sthmux-$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist).zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --keepParent "$APP" "$ZIP"
  shasum -a 256 "$ZIP"
fi
[ "${1:-}" = install ] || exit 0
STAGE="$HOME/Applications/.sthmux-install"
put_back() { [ -d "$HOMEAPP" ] || [ ! -d "$STAGE/old/sthmux.app" ] || mv "$STAGE/old/sthmux.app" "$HOMEAPP"; }
trap put_back EXIT
put_back
rm -rf "$STAGE"
mkdir -p "$STAGE/old"
ditto "$APP" "$STAGE/sthmux.app"
[ ! -d "$HOMEAPP" ] || mv "$HOMEAPP" "$STAGE/old/sthmux.app"
mv "$STAGE/sthmux.app" "$HOMEAPP"
rm -rf "$STAGE" "$APP"
mdimport "$HOMEAPP" || true
echo "installed in $HOMEAPP"
if pgrep -qf "^$HOMEAPP/Contents/MacOS/sthmux"; then echo "sthmux is open: quit and reopen it to get the new version"; fi
