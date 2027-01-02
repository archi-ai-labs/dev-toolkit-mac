#!/bin/zsh
# ⌥⌘ and a flick (Clip/FlickSign.swift) as a small app beside the installed Dev Buddy, which is neither read nor changed.
#   run.sh try DIR   compile "Dev Buddy Flick Trial.app" into DIR and open it. It needs no permission; quit it from the menu bar.
set -euo pipefail
here=${0:A:h}; mac=${here:h:h}; out=${2:-}
[[ "${1:-}" == try && -n "$out" ]] || { sed -n 2,3p "$0"; exit 2; }
app="${out:A}/Dev Buddy Flick Trial.app"; mkdir -p "$app/Contents/MacOS"
swiftc -O -j4 -target arm64-apple-macos26.0 -o "$app/Contents/MacOS/FlickTrial" "$mac"/Lang.swift "$mac"/Clip/{HotKey,FlickCode,FlickSign,KeyLoop}.swift "$here/try/main.swift"
print -r -- '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.devtools.flick-trial</string><key>CFBundleName</key><string>Dev Buddy Flick Trial</string><key>CFBundleExecutable</key><string>FlickTrial</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>' > "$app/Contents/Info.plist"
codesign --force -s - "$app"
open -g "$app"
