#!/bin/zsh
# The reader (Buddy/BuddyReader.swift) in a trial app beside the installed one: Tests/FirstRun/run.sh's build, then its own name and
# bundle id. Nothing of the installed app is read or changed; nothing is installed.
#   run.sh build DIR            compile "Dev Buddy Reader Trial.app" into DIR
#   run.sh try DIR              open it on the news, with real papers: press a headline
#   run.sh pictures DIR         made-up articles in the reader, light and dark, and every way it says no, into DIR/pictures
#   run.sh live DIR             the keys, the way back and what stays in place, with made-up articles; it shows for some seconds
#   run.sh time DIR LINK...     open real links in it and print the time until the words are drawn, memory and processor time
#   run.sh pages DIR SHOTS LINK...   the same links as the paper's own page: time, processes, memory; a picture of each into SHOTS
#   run.sh guard DIR            what a made-up hostile page can reach; no window is shown
#   run.sh still DIR            a long article does not grow or stall while it is scrolled; no window is shown
#   run.sh scroll DIR LINK...   the same measured on real articles; no window is shown
#   run.sh opening DIR LINK...  the time from press to words, without the network; no window is shown
# live, time and pages put windows on the screen, and live takes the keyboard: only when nobody is at the Mac, or they agreed.
# OPT=-Onone compiles faster.
set -euo pipefail
here=${0:A:h}; first=${here:h}/FirstRun/run.sh; do=${1:-}; out=${2:-}
[[ -n "$out" ]] || { sed -n 2,16p "$0"; exit 2; }
out=${out:A}; home="$out/home"; app="$out/Dev Buddy Reader Trial.app"; bin="$app/Contents/MacOS/DevBuddyTrial"; id=local.devtools.reader-trial
case "$do" in
build)
  mkdir -p "$out"; TRY="$here/try/main.swift" "$first" build "$out"
  [[ -e "$app" ]] && mv "$app" "$out/app.old-$(date +%s)"
  mv "$out/Dev Buddy Trial.app" "$app"
  plutil -replace CFBundleIdentifier -string $id "$app/Contents/Info.plist"
  plutil -replace CFBundleName -string "Dev Buddy Reader Trial" "$app/Contents/Info.plist"
  codesign --force -s - "$app" ;;
try)
  osascript -e 'quit app id "'$id'"' 2>/dev/null || true; sleep 1   # an older trial
  mkdir -p "$home/Library/Application Support" "$home/Library/Preferences" "$home/.now-dashboard"
  # The installed app holds the usual shortcuts: ⌃⌘ and a letter here.
  key() { print -rn -- "\"$1\":{\"keyCode\":$2,\"mods\":4352,\"code\":\"Key$3\",\"label\":\"⌃⌘$3${4:-}\",\"symbol\":\"⌃⌘\"}" }
  print -r -- "{\"hotkeys\":{$(key clip 9 V),$(key translate 17 T ' T'),$(key speak 1 S),$(key send 5 G),$(key open 16 Y)}}" > "$home/.now-dashboard/settings.json"
  defaults write $id setupShown -bool true; defaults write $id appLanguage vi; defaults write $id start.simple -bool false
  defaults write $id buddy.on -bool true; defaults write $id buddy.welcomed -bool true; defaults write $id buddy.out.news -bool true
  defaults read $id buddy.out.sources >/dev/null 2>&1 || defaults write $id buddy.out.sources -array vnexpress tuoitre thanhnien dantri genk bbc guardian techcrunch
  open "$app" --args --news ;;
pictures) mkdir -p "$out/pictures"; CFFIXED_USER_HOME="$home" "$bin" --pictures "$out/pictures" ;;
live) CFFIXED_USER_HOME="$home" "$bin" --live -buddy.out.news YES -buddy.out.count 20 -appLanguage vi ;;
pages) shift 2; mkdir -p "$1"; CFFIXED_USER_HOME="$home" "$bin" --pages "$@" ;;
still) CFFIXED_USER_HOME="$home" "$bin" --still ;;
scroll) shift 2; CFFIXED_USER_HOME="$home" "$bin" --scroll "$@" ;;
opening) shift 2; CFFIXED_USER_HOME="$home" "$bin" --opening "$@" ;;
guard) CFFIXED_USER_HOME="$home" "$bin" --guard ;;
time) shift 2; CFFIXED_USER_HOME="$home" "$bin" --time "$@" ;;
*) sed -n 2,16p "$0"; exit 2 ;;
esac
