#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
app=.build/ShelfFixture.app
mkdir -p "$app/Contents/MacOS"
swiftc -swift-version 5 -sdk "$(xcrun --show-sdk-path)" -D DRAG_TEST Sources/*.swift Tests/DragFixture.swift -o "$app/Contents/MacOS/ShelfFixture"
sed 's/OpenShelf/ShelfFixture/g;s/org.openshelf.mac/org.openshelf.fixture/g;s/<true\/>/<false\/>/' Info.plist > "$app/Contents/Info.plist"
codesign -f -s - "$app"
