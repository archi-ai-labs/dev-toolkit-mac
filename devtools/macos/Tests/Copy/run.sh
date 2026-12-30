#!/bin/zsh
# The card after ⌘C (Clip/CopyOffer.swift, SelectionBadge.swift) in a trial app beside the installed one: Tests/FirstRun/run.sh's
# build, then its own name and bundle id. Nothing of the installed app is read or changed; nothing is installed.
#   run.sh build DIR      compile "Dev Buddy Copy Trial.app" into DIR
#   run.sh try DIR        open it, past the first-launch start; it watches the real clipboard, its ⌘⇧V is ⌃⌘V. An installed
#                         Dev Buddy with the card shows its own too, above the pointer; the trial's stands under it
#   run.sh cards DIR      made-up copies on a clipboard of its own, the cards checked, pressed and typed in, all beyond the edge of
#                         the screen: nothing shows and the keyboard stays where it is
#   run.sh live DIR       the little that needs the real screen and keyboard (some 20 seconds). Tests/onscreen.sh lets it run only at
#                         a Mac nobody uses, or with --user-agreed at the end
#   run.sh pictures DIR   the button's kinds, the settings and the usage page with made-up counts, into DIR/pictures
# OPT=-Onone compiles faster.
set -euo pipefail
here=${0:A:h}; first=${here:h}/FirstRun/run.sh; do=${1:-}; out=${2:-}
[[ -n "$out" ]] || { sed -n 2,13p "$0"; exit 2; }
out=${out:A}; home="$out/home"; app="$out/Dev Buddy Copy Trial.app"; bin="$app/Contents/MacOS/DevBuddyTrial"; id=local.devtools.copy-trial
# The tests run in a copy with an id of its own: they clear and change settings, and somebody may be using the trial.
own() {
  id=local.devtools.copy-check; home="$out/check/home"; mkdir -p "$home"
  ditto "$app" "$out/check/Dev Buddy Copy Check.app"; app="$out/check/Dev Buddy Copy Check.app"; bin="$app/Contents/MacOS/DevBuddyTrial"
  plutil -replace CFBundleIdentifier -string $id "$app/Contents/Info.plist"
  codesign --force -s - "$app"
}
case "$do" in
build)
  mkdir -p "$out"; TRY="$here/try/main.swift" "$first" build "$out"
  [[ -e "$app" ]] && mv "$app" "$out/app.old-$(date +%s)"
  mv "$out/Dev Buddy Trial.app" "$app"
  plutil -replace CFBundleIdentifier -string $id "$app/Contents/Info.plist"
  plutil -replace CFBundleName -string "Dev Buddy Copy Trial" "$app/Contents/Info.plist"
  codesign --force -s - "$app" ;;
try)
  osascript -e 'quit app id "'$id'"' 2>/dev/null || true; sleep 1   # an older trial
  mkdir -p "$home/Library/Application Support" "$home/Library/Preferences" "$home/.now-dashboard"
  # The installed app holds the usual shortcuts: ⌃⌘ and a letter here.
  key() { print -rn -- "\"$1\":{\"keyCode\":$2,\"mods\":4352,\"code\":\"Key$3\",\"label\":\"⌃⌘$3${4:-}\",\"symbol\":\"⌃⌘\"}" }
  print -r -- "{\"hotkeys\":{$(key clip 9 V),$(key translate 17 T ' T'),$(key speak 1 S),$(key send 5 G),$(key open 16 Y)}}" > "$home/.now-dashboard/settings.json"
  defaults write $id setupShown -bool true; defaults write $id appLanguage vi; defaults write $id start.simple -bool false
  open "$app" ;;
cards)
  own
  defaults delete $id 2>/dev/null || true
  CFFIXED_USER_HOME="$home" "$bin" --offscreen -appLanguage en -clip.clearOnLock NO ;;
live)
  [[ -n "${ONSCREEN_OK:-}" ]] || exec "$here/../onscreen.sh" ${${3:-}:+--user-agreed} "$0" live "$out"
  own
  defaults delete $id 2>/dev/null || true
  CFFIXED_USER_HOME="$home" "$bin" --live -setupShown YES -start.simple NO -appLanguage en -clip.clearOnLock NO ;;
pictures)
  own
  mkdir -p "$out/pictures"; "$bin" --badges "$out/pictures"; "$bin" --panels "$out/pictures"
  data="$home/Library/Application Support/Dev Tools/usage"; mkdir -p "$data"
  python3 - "$data/$(date +%Y-%m).jsonl" <<'PY'
import json, sys, time
t = int(time.time() * 1000) - 3_600_000
def rows(kind, app, used, closed, quiet=0):
    both = {"kind": kind, "app": app}
    return [{"e": "copy.shown", **both}] * (used + closed) + [{"e": "copy.outcome", **both, "outcome": "used", "ms": 900}] * used \
        + [{"e": "copy.outcome", **both, "outcome": "closed", "ms": 2000}] * closed + [{"e": "copy.quiet", **both}] * quiet
all = rows("translate", "com.apple.Safari", 14, 9) + rows("translate", "com.apple.TextEdit", 0, 8, 21) + rows("mask", "com.apple.Terminal", 5, 1) \
    + rows("decode", "com.apple.Terminal", 6, 3) + rows("send", "com.apple.finder", 3, 2) + [{"e": "hotkey.clip"}] * 11 + [{"e": "hotkey.palette"}] * 4 + [{"e": "hotkey.send"}] * 2
open(sys.argv[1], "w").write("".join(json.dumps({"t": t + i, **r}) + "\n" for i, r in enumerate(all)))
PY
  defaults delete $id 2>/dev/null || true
  "$bin" --made-up-habits   # TextEdit closed again and again, Notes switched off
  for page in clipset set-keys set-usage; do for lang in vi en; do for look in light dark; do
    tab=$page; [[ $page == set-* ]] && tab="set' + (setSec = '${page#set-}', '') + '"   # it goes into setTab('…')
    CFFIXED_USER_HOME="$home" "$bin" --probe-tab "$tab" "$out/pictures/$page-$lang-$look.png" -look $look -appLanguage $lang -setupShown YES -start.simple NO > "$out/pictures/$page-$lang-$look.txt" &
  done; done; wait; done ;;   # four at a time
*) sed -n 2,13p "$0"; exit 2 ;;
esac
