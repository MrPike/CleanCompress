#!/bin/bash
# Hand-build CleanCompress.app with swiftc (no Xcode project needed).
# Usage: bash build.sh
set -euo pipefail
cd "$(dirname "$0")"

BUILD=$(mktemp -d ./build.XXXXXXXX)
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/CleanCompress.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"

xcrun -sdk macosx swiftc -O -swift-version 6 \
    -target arm64-apple-macos14.0 \
    -module-name CleanCompress \
    -o "$APP/Contents/MacOS/CleanCompress" \
    Sources/FinderRequest.swift \
    Sources/AtomBanner.swift \
    Sources/CleanCompressApp.swift \
    Sources/CleanZip.swift \
    Sources/ExclusionConfig.swift \
    Sources/SettingsView.swift \
    -framework AppKit \
    -framework SwiftUI \
    -framework Foundation \
    -framework UserNotifications

EXT="$APP/Contents/PlugIns/FinderExtension.appex"
mkdir -p "$EXT/Contents/MacOS"
cp FinderExtension/Info.plist "$EXT/Contents/Info.plist"
xcrun -sdk macosx swiftc -O -swift-version 6 \
    -target arm64-apple-macos14.0 -module-name FinderExtension \
    -application-extension -parse-as-library -Xlinker -e -Xlinker _NSExtensionMain \
    -o "$EXT/Contents/MacOS/FinderExtension" FinderExtension/FinderMenu.swift Sources/FinderRequest.swift

codesign -f --options runtime -s - --entitlements FinderExtension/FinderExtension.entitlements "$EXT"
codesign --verify --strict "$EXT"
codesign -f --options runtime -s - "$APP"
codesign --verify --strict "$APP"
if [[ -e CleanCompress.app ]]; then
    mv CleanCompress.app "$BUILD/previous.app"
fi
if ! mv "$APP" CleanCompress.app; then
    if [[ -e "$BUILD/previous.app" ]]; then
        mv "$BUILD/previous.app" CleanCompress.app || trap - EXIT
    fi
    exit 1
fi
echo "Built CleanCompress.app"
