#!/bin/bash
# Builds "CSV Editor.app" into ./build. Pass --install to also copy it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/CSV Editor.app"

swift build -c release

if [ ! -f build/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/CSVEditor "$APP/Contents/MacOS/CSVEditor"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
  DEST="$HOME/Applications/CSV Editor.app"
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  # Don't register it with lsregister from here: macOS marks apps registered by a script as
  # "launch-disabled", and then downloaded files opened with them hit Gatekeeper's malware check.
  # Opening the app once from Finder registers it as trusted.
  echo "Installed $DEST"
  echo "Open it once from Finder (double-click it in ~/Applications) before using it for downloaded files."
fi
