#!/bin/bash
# Hand-build CleanCompress.app with swiftc (no Xcode project needed).
# Usage: bash build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP=CleanCompress.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

cp Resources/Info.plist "$APP/Contents/Info.plist"

xcrun -sdk macosx swiftc -O -swift-version 5 \
    -target arm64-apple-macos14.0 \
    -module-name CleanCompress \
    -o "$APP/Contents/MacOS/CleanCompress" \
    Sources/AtomBanner.swift \
    Sources/CleanCompressApp.swift \
    Sources/CleanZip.swift \
    Sources/ExclusionConfig.swift \
    Sources/SettingsView.swift \
    -framework AppKit \
    -framework SwiftUI \
    -framework Foundation \
    -framework UserNotifications

codesign -f -s - "$APP"
echo "Built $APP"
