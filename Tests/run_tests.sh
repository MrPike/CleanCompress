#!/bin/bash
# Builds and runs the standalone CleanZip test harness.
# Usage: bash Tests/run_tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT

xcrun -sdk macosx swiftc -swift-version 6 -D TESTING -target "$(uname -m)-apple-macos14.0" \
    -o "$BUILD/cleanzip_tests" \
    Tests/main.swift \
    FinderExtension/FinderMenu.swift \
    Sources/*.swift \
    -framework Foundation

"$BUILD/cleanzip_tests"
