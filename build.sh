#!/bin/bash
# Builds "JSON Desk.app" (in build/) from Sources/. Needs Xcode's command line tools.
#   ./build.sh             build it
#   ./build.sh --install   build it, copy it to ~/Applications (Spotlight, Launchpad, Open With), shortcut on the Desktop
#   ./build.sh --test      run the JSON reader and writer's tests
set -euo pipefail
cd "$(dirname "$0")"
FLAGS=(-O -swift-version 5 -target arm64-apple-macos14.0)
mkdir -p build

if [ "${1:-}" = "--test" ]; then
  xcrun swiftc "${FLAGS[@]}" Sources/JSON.swift Tests/main.swift -o build/json-tests
  exec ./build/json-tests
fi

APP="build/JSON Desk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
xcrun swiftc "${FLAGS[@]}" -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/JSON Desk"
cp Info.plist "$APP/Contents/Info.plist"

if [ ! -f build/AppIcon.icns ] || [ MakeIcon.swift -nt build/AppIcon.icns ]; then
  xcrun swift MakeIcon.swift build/icon-1024.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
    sips -z $((s * 2)) $((s * 2)) build/icon-1024.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build/icon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/marked.umd.js Resources/marked-LICENSE.txt "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $PWD/$APP"

if [ "${1:-}" = "--install" ]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/"JSON Desk.app"
  cp -R "$APP" ~/Applications/
  ln -sfn ~/Applications/"JSON Desk.app" ~/Desktop/"JSON Desk"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f ~/Applications/"JSON Desk.app"
  echo "Installed ~/Applications/JSON Desk.app, shortcut on the Desktop"
fi
