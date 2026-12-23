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
sed "s/@VERSION@/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
for bundle in "$BIN"/Daykeep_*.bundle; do [[ -d "$bundle" ]] && cp -R "$bundle" "$APP/Contents/Resources/"; done
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
(cd dist && ditto -c -k --keepParent Daykeep.app "Daykeep-$VERSION.zip")
du -sh "$APP" "dist/Daykeep-$VERSION.zip"
