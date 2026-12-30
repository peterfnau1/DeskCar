#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
FLAGS="-O -swift-version 5 -framework AppKit -framework CoreMotion -framework QuartzCore -framework ApplicationServices -framework Carbon -framework Network -framework CryptoKit -framework CoreImage"
SOURCES=(main.swift Multiplayer.swift Updater.swift)
APP_NAME="DeskDrift"
swiftc $FLAGS -target arm64-apple-macosx14.0 -o build/DeskDrift-arm64 "${SOURCES[@]}"
if swiftc $FLAGS -target x86_64-apple-macosx14.0 -o build/DeskDrift-x86_64 "${SOURCES[@]}"; then
  lipo -create build/DeskDrift-arm64 build/DeskDrift-x86_64 -output build/DeskDrift
else
  echo "x86_64 build unavailable; using arm64 only"
  cp build/DeskDrift-arm64 build/DeskDrift
fi
rm -rf "build/${APP_NAME}.app" build/DeskCar.app "build/Desktop Drift.app"
mkdir -p "build/${APP_NAME}.app/Contents/MacOS"
cp build/DeskDrift "build/${APP_NAME}.app/Contents/MacOS/DeskDrift"
cp Info.plist "build/${APP_NAME}.app/Contents/Info.plist"
codesign --force --deep --sign - "build/${APP_NAME}.app"
rm -f build/DeskDrift-arm64 build/DeskDrift-x86_64 build/DeskDrift
echo "Built build/${APP_NAME}.app"
