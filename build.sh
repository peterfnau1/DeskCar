#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
FLAGS="-O -swift-version 5 -framework AppKit -framework CoreMotion -framework QuartzCore -framework ApplicationServices -framework Carbon -framework Network -framework CryptoKit -framework CoreImage"
SOURCES=(main.swift Multiplayer.swift Updater.swift)
APP_NAME="Desktop Drift"
swiftc $FLAGS -target arm64-apple-macosx14.0 -o build/DesktopDrift-arm64 "${SOURCES[@]}"
if swiftc $FLAGS -target x86_64-apple-macosx14.0 -o build/DesktopDrift-x86_64 "${SOURCES[@]}"; then
  lipo -create build/DesktopDrift-arm64 build/DesktopDrift-x86_64 -output build/DesktopDrift
else
  echo "x86_64 build unavailable; using arm64 only"
  cp build/DesktopDrift-arm64 build/DesktopDrift
fi
rm -rf "build/${APP_NAME}.app" build/DeskCar.app
mkdir -p "build/${APP_NAME}.app/Contents/MacOS"
cp build/DesktopDrift "build/${APP_NAME}.app/Contents/MacOS/DeskCar"
cp Info.plist "build/${APP_NAME}.app/Contents/Info.plist"
codesign --force --deep --sign - "build/${APP_NAME}.app"
rm -f build/DesktopDrift-arm64 build/DesktopDrift-x86_64 build/DesktopDrift
echo "Built build/${APP_NAME}.app"
