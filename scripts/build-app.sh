#!/bin/bash
# Builds dist/Daykeep.app and dist/Daykeep-<version>.zip for Apple Silicon.
# Signs with SIGN_IDENTITY when it is set, otherwise ad hoc, which is enough for your own Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
VERSION="$(cat VERSION)"
APP=dist/Daykeep.app
swift build -c release --product Daykeep
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN="$(swift build -c release --show-bin-path)"
cp "$BIN/Daykeep" "$APP/Contents/MacOS/"
strip -Sx "$APP/Contents/MacOS/Daykeep"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# macOS compares this number. It only goes up, also after the versions were renumbered: 1.5.0 is 1050.
BUILD="$(awk -F. '{print $1*1000+$2*10+$3}' VERSION)"
sed -e "s/@VERSION@/$VERSION/g" -e "s/@BUILD@/$BUILD/g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp -R Resources/Help Resources/Fonts Resources/Logo "$APP/Contents/Resources/"
cp Resources/MenuBar/*.png "$APP/Contents/Resources/"
cp Resources/Sounds/*.caf "$APP/Contents/Resources/" # macOS looks for notification sounds here, not in a folder
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
# Leave out extended attributes: unzip would turn them into files that break the signature.
(cd dist && ditto -c -k --norsrc --noextattr --noqtn --keepParent Daykeep.app "Daykeep-$VERSION.zip")
CHECK="$(mktemp -d)"
unzip -q "dist/Daykeep-$VERSION.zip" -d "$CHECK"
codesign --verify --deep --strict "$CHECK/Daykeep.app"
rm -rf "$CHECK"
du -sh "$APP" "dist/Daykeep-$VERSION.zip"
