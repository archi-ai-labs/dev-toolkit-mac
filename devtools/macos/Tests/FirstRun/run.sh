#!/bin/zsh
# Dev Buddy as somebody sees it right after installing it, beside the installed app: its own bundle id, home folder, Keychain
# names, background-service names, port and shortcuts. Nothing of the installed app is read or changed; nothing is installed.
#   run.sh build DIR       compile "Dev Buddy Trial.app" into DIR
#   run.sh try DIR         open it as if just installed (the last try's folder is moved aside); macOS's questions are real
#   run.sh pictures DIR    the permission card and the start page, Vietnamese and English, light and dark, into DIR/pictures
#   run.sh flow DIR        the card's steps with pretend answers instead of macOS's; the card shows on the screen for a moment
#   run.sh live DIR        the whole app for some seconds, as new and as known already; its own clipboard, pretend answers
# flow and live take the screen: Tests/onscreen.sh lets them run only at a Mac nobody uses, or with --user-agreed at the end.
# OPT=-Onone compiles faster.
set -euo pipefail
here=${0:A:h}; mac=${here:h:h}; do=${1:-}; out=${2:-}
[[ -n "$out" ]] || { sed -n 2,11p "$0"; exit 2; }
out=${out:A}; app="$out/Dev Buddy Trial.app"; home="$out/home"; bin="$app/Contents/MacOS/DevBuddyTrial"
if [[ $do == (flow|live) && -z "${ONSCREEN_OK:-}" ]]; then exec "$here/../onscreen.sh" ${${3:-}:+--user-agreed} "$0" "$do" "$out"; fi
case "$do" in
build)
  src="$out/src"; [[ -e "$src" ]] && mv "$src" "$out/src.old-$(date +%s)"
  mkdir -p "$src" "$app/Contents/MacOS" "$app/Contents/Resources" "$home"
  cp -R "$mac"/{Stats,Now,Tools,Clip,Typing,Health,Buddy,Habits,Agent,AgentHost,Term,Pointer,Sync} "$mac/DevTools.swift" "$mac/Lang.swift" "$src/"
  # Names shared by every Dev Buddy on this Mac: the Keychain's and launchd's. Each must be found, or the build stops.
  rename() { grep -qF "$2" "$src/$1" || { print -u2 "not found in $1: $2"; exit 1; }; sed -i '' "s|$2|$3|g" "$src/$1" }
  rename Clip/Vault.swift '"local.devtools.vault"' '"local.devtools.trial.vault"'
  rename Clip/Translators.swift '"local.clipstack"' '"local.devtools.trial.key"'
  rename Buddy/ShareNet.swift '"local.devtools.share"' '"local.devtools.trial.share"'
  rename Now/NowClient.swift '"io.github.archi-ai-labs.now-dash"' '"local.devtools.trial.now"'
  rename Health/HealthCLI.swift '"local.devtools.mac-health"' '"local.devtools.trial.health"'
  rename Health/HealthCLI.swift '"local.devtools.mac-health.alerts"' '"local.devtools.trial.health.alerts"'
  python3 "$mac/Now/make-tones.py" "$mac/../../now/public/styles.css" > "$src/Tones.swift"
  print -r -- 'enum NowConfig { static let root = "/nonexistent"; static let port = "4499" }' > "$src/NowConfig.swift"
  cp "$mac/../index.html" "$mac/Habits/habit-core.js" "$mac/Pointer/Creature.metal" "$mac/Buddy/DayView.metal" "$mac/Clip/popular-sites.xz" "$app/Contents/Resources/"
  cp -R "$mac/Habits/ui" "$app/Contents/Resources/habit-ui"
  say() { sed -n "s|.*<key>$1</key><string>\(.*\)</string>.*|\1|p" "$mac/build.sh" }
  commit=$(git -C "$mac" rev-parse --short HEAD); [[ -z "$(git -C "$mac" status --porcelain)" ]] || commit+=+
  number=$(sed -n 's/^version=//p' "$mac/build.sh" | head -1)
  since=$(git -C "$mac" rev-list --count "devtools--v$number..HEAD" 2>/dev/null || print 0); number=${number%.*}.$(( ${number##*.} + since ))
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.devtools.first-run-trial</string><key>CFBundleName</key><string>Dev Buddy Trial</string>
  <key>CFBundleExecutable</key><string>DevBuddyTrial</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/>
  <key>CFBundleShortVersionString</key><string>$number trial</string><key>CFBundleVersion</key><string>1</string>
  <key>DevToolsCommit</key><string>$commit</string>
  <key>NSMicrophoneUsageDescription</key><string>$(say NSMicrophoneUsageDescription)</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>$(say NSSpeechRecognitionUsageDescription)</string>
  <key>NSAppleEventsUsageDescription</key><string>$(say NSAppleEventsUsageDescription)</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>LSEnvironment</key><dict><key>CFFIXED_USER_HOME</key><string>$home</string></dict>
</dict></plist>
PLIST
  cd "$src"
  swiftc ${=OPT:--O} -j8 -target arm64-apple-macos26.0 -o "$bin" "${TRY:-$here/try/main.swift}" DevTools.swift Lang.swift Tones.swift NowConfig.swift \
    {Stats,Now,Tools,Clip,Typing,Health,Buddy,Habits,Agent,AgentHost,Term}/*.swift Pointer/*.swift Sync/*.swift \
    -framework AppKit -framework WebKit -framework JavaScriptCore -framework Carbon -framework NaturalLanguage \
    -framework CoreWLAN -framework IOKit -framework SystemConfiguration
  codesign --force -s - "$app" ;;
try)
  [[ -e "$home" ]] && mv "$home" "$home.old-$(date +%s)"
  defaults delete local.devtools.first-run-trial 2>/dev/null || true   # its settings are in ~/Library/Preferences under its own name
  mkdir -p "$home/Library/Application Support" "$home/Library/Preferences" "$home/.now-dashboard"
  # The installed app holds the usual shortcuts: ⌃⌘ and a letter here.
  key() { print -rn -- "\"$1\":{\"keyCode\":$2,\"mods\":4352,\"code\":\"Key$3\",\"label\":\"⌃⌘$3${4:-}\",\"symbol\":\"⌃⌘\"}" }
  print -r -- "{\"hotkeys\":{$(key clip 9 V),$(key translate 17 T ' T'),$(key speak 1 S),$(key send 5 G),$(key open 16 Y)}}" > "$home/.now-dashboard/settings.json"
  open "$app" ;;
pictures)
  mkdir -p "$out/pictures"
  CFFIXED_USER_HOME="$home" "$bin" --cards "$out/pictures"
  for page in ${=PAGES:-start sys clip set}; do for lang in vi en; do for look in light dark; do
    CFFIXED_USER_HOME="$home" "$bin" --probe-tab $page "$out/pictures/$page-$lang-$look.png" -look $look -appLanguage $lang -start.simple YES -start.done "${DONE:-()}" > "$out/pictures/$page-$lang-$look.txt" &
  done; done; wait; done ;;   # four at a time
flow) CFFIXED_USER_HOME="$home" "$bin" --flow ;;
live)   # one after the other: they share their settings
  for who in new known; do
    defaults delete local.devtools.first-run-trial 2>/dev/null || true
    tmp=$(mktemp -d "$out/live.XXXX"); mkdir -p "$tmp/Library/Application Support"
    [[ $who == new ]] || defaults write local.devtools.first-run-trial setupShown -bool true
    print "— $who"; CFFIXED_USER_HOME="$tmp" "$bin" --live $who || true
  done
  defaults delete local.devtools.first-run-trial ;;
*) sed -n 2,11p "$0"; exit 2 ;;
esac
