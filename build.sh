#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
FLAGS="-O -swift-version 5 -framework AppKit -framework CoreMotion -framework QuartzCore -framework ApplicationServices -framework Carbon -framework Network -framework CryptoKit -framework CoreImage"
SOURCES=(main.swift Multiplayer.swift Updater.swift)
swiftc $FLAGS -target arm64-apple-macosx14.0 -o build/DeskCar-arm64 "${SOURCES[@]}"
if swiftc $FLAGS -target x86_64-apple-macosx14.0 -o build/DeskCar-x86_64 "${SOURCES[@]}"; then
  lipo -create build/DeskCar-arm64 build/DeskCar-x86_64 -output build/DeskCar
else
  echo "x86_64 build unavailable; using arm64 only"
  cp build/DeskCar-arm64 build/DeskCar
fi
rm -rf build/DeskCar.app
mkdir -p build/DeskCar.app/Contents/MacOS
cp build/DeskCar build/DeskCar.app/Contents/MacOS/DeskCar
cp Info.plist build/DeskCar.app/Contents/Info.plist
codesign --force --deep --sign - build/DeskCar.app
rm -f build/DeskCar-arm64 build/DeskCar-x86_64 build/DeskCar
echo "Built build/DeskCar.app"
