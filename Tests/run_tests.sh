#!/bin/bash
# Builds and runs the standalone CleanZip test harness.
# Usage: bash Tests/run_tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT

xcrun -sdk macosx swiftc -swift-version 5 \
    -o "$BUILD/cleanzip_tests" \
    Tests/main.swift \
    Sources/CleanZip.swift \
    Sources/ExclusionConfig.swift \
    -framework Foundation

"$BUILD/cleanzip_tests"
