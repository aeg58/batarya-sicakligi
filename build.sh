#!/bin/sh
# Derler ve uygulama paketini kurar: build/BataryaSicakligi.app
# Gereken: Xcode Command Line Tools (swiftc). Bağımlılık yok.
set -eu
cd "$(dirname "$0")"
APP=build/BataryaSicakligi.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -whole-module-optimization -framework AppKit -framework IOKit -framework SwiftUI Sources/main.swift -o "$APP/Contents/MacOS/BataryaSicakligi"
strip -x "$APP/Contents/MacOS/BataryaSicakligi" 2>/dev/null || true
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "derlendi: $APP ($(du -sh "$APP" | cut -f1))"
