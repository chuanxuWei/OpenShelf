#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [[ -z "${DEVELOPER_DIR:-}" && -d /Library/Developer/CommandLineTools ]]; then
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
mkdir -p .build
flags=(-swift-version 5 -sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macos13.0")
if [[ ${1:-} == test ]]; then
  swiftc "${flags[@]}" Sources/Core.swift Sources/Language.swift Tests/main.swift -o .build/tests
  .build/tests
  exit
fi
if [[ ${1:-} == entrance-test ]]; then
  swiftc "${flags[@]}" -D ENTRANCE_TEST Sources/*.swift Tests/Entrance.swift -o .build/entrance-test
  .build/entrance-test
  exit
fi
app=build/OpenShelf.app
mkdir -p "$app/Contents/MacOS"
swiftc "${flags[@]}" Sources/*.swift -o "$app/Contents/MacOS/OpenShelf"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
