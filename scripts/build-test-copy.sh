#!/bin/bash
# Builds dist/Daykeep Test.app: the same app, completely apart from the real one. It has its own name, data,
# settings and reminders, can't open at login, and leaves the Quick add shortcut to the real Daykeep.
# See the first launch again with: open -n "dist/Daykeep Test.app" --args -showSunrise YES
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
APP="dist/Daykeep Test.app"
FLAGS=(-c release --product Daykeep --scratch-path .build/test-copy -Xswiftc -DDAYKEEP_TEST)
swift build "${FLAGS[@]}"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build "${FLAGS[@]}" --show-bin-path)/Daykeep" "$APP/Contents/MacOS/Daykeep Test"
sed -e "s/@VERSION@/$(cat VERSION)/g" -e "s/@BUILD@/$(awk -F. '{print $1*1000+$2*10+$3}' VERSION)/g" -e 's/com\.daykeep\.app/com.daykeep.test/' \
    -e 's/\(CFBundleName<\/key><string>\)Daykeep/\1Daykeep Test/' -e 's/\(CFBundleExecutable<\/key><string>\)Daykeep/\1Daykeep Test/' Resources/Info.plist > "$APP/Contents/Info.plist"
cp -R Resources/Help Resources/Fonts Resources/Logo Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/MenuBar/*.png Resources/Sounds/*.caf "$APP/Contents/Resources/"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
