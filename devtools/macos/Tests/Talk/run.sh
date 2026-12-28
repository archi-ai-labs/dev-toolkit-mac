#!/bin/zsh
# Talking with the buddy, on its own beside the installed app: its own bundle id, settings and home folder; nothing is installed.
#   run.sh build DIR       compile "Talk trial.app" into DIR
#   run.sh try DIR         open it, with the real microphone (macOS asks for the microphone and speech recognition)
#   run.sh turns DIR       six turns with made-up speech and known words; the model and the voice are the real ones
#   run.sh pictures DIR    every state of the screen into DIR/pictures
#   run.sh recognize DIR   the six turns through macOS speech recognition (asks for the permission; the made-up speech goes to Apple)
# OMLX=http://127.0.0.1:PORT where oMLX does not listen on its usual port.  OPT=-Onone compiles faster.
set -euo pipefail
here=${0:A:h}; mac=${here:h:h}; do=${1:-}; out=${2:-}
[[ -n "$out" ]] || { sed -n 2,8p "$0"; exit 2; }
out=${out:A}; app="$out/Talk trial.app"; home="$out/home"; bin="$app/Contents/MacOS/talk"
omlx=${OMLX:-$(plutil -extract server.port raw ~/.omlx/settings.json 2>/dev/null | sed 's|^|http://127.0.0.1:|' || true)}
case "$do" in
build)
  mkdir -p "$app/Contents/MacOS" "$home/Library/Application Support"
  python3 "$mac/Now/make-tones.py" "$mac/../../now/public/styles.css" > "$out/Tones.swift"
  print -r -- 'enum NowConfig { static let root = "/nonexistent"; static let port = "4400" }' > "$out/NowConfig.swift"
  say() { sed -n "s|.*<key>$1</key><string>\(.*\)</string>.*|\1|p" "$mac/build.sh" }
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.devtools.talk-trial</string><key>CFBundleName</key><string>Talk trial</string>
  <key>CFBundleExecutable</key><string>talk</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>$(say NSMicrophoneUsageDescription)</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>$(say NSSpeechRecognitionUsageDescription)</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>LSEnvironment</key><dict><key>CFFIXED_USER_HOME</key><string>$home</string><key>OMLX</key><string>$omlx</string></dict>
</dict></plist>
PLIST
  swiftc ${OPT:--O} -j8 -target arm64-apple-macos26.0 -o "$bin" "$here/try/main.swift" "$mac/DevTools.swift" "$mac/Lang.swift" "$mac"/{Stats,Now,Tools,Clip,Health,Buddy,Habits,Agent,AgentHost,Term}/*.swift "$out/Tones.swift" "$out/NowConfig.swift"
  codesign --force -s - "$app" ;;
try) open "$app" ;;
turns) CFFIXED_USER_HOME="$home" OMLX="$omlx" "$bin" --turns ;;
pictures) CFFIXED_USER_HOME="$home" OMLX="$omlx" "$bin" --pictures "$out/pictures" ;;
recognize) rm -f "$out/recognize.txt"; open -W --stdout "$out/recognize.txt" "$app" --args --recognize || true; cat "$out/recognize.txt" ;;
*) sed -n 2,8p "$0"; exit 2 ;;
esac
