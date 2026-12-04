#!/bin/bash
# Builds DockPin.app. Needs only the Xcode Command Line Tools (xcode-select --install).
# Usage:  bash build.sh            -> builds DockPin.app here
#         bash build.sh --install  -> builds and copies it to /Applications, then launches it
set -euo pipefail
cd "$(dirname "$0")"

APP="DockPin.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos13.0" \
  -o "$APP/Contents/MacOS/DockPin" \
  Sources/main.swift \
  -framework AppKit -framework ServiceManagement

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x DockPin 2>/dev/null || true
  rm -rf "/Applications/$APP"
  ditto "$APP" "/Applications/$APP"
  open "/Applications/$APP"
  echo "Installed to /Applications and launched"
fi
