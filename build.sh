#!/bin/bash
set -e
cd "$(dirname "$0")"
swift build -c release --arch arm64 --arch x86_64
APP=build/AppVolumes.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/apple/Products/Release/AppVolumes "$APP/Contents/MacOS/"
strip -x "$APP/Contents/MacOS/AppVolumes"
cp Info.plist "$APP/Contents/"
if [ ! -f build/AppIcon.icns ]; then
  swiftc -O tools/icon.swift -o build/icongen
  build/icongen build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - --identifier com.local.AppVolumes "$APP"
echo "Built: $PWD/$APP"
