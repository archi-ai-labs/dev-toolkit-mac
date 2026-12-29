#!/bin/zsh
# Typing (the keyboard of each app, masked paste) in a trial app beside the installed one: Tests/FirstRun/run.sh's build, with
# its own name, data and shortcuts (⌃⌘ and a letter). Nothing of the installed app is read or changed; nothing is installed.
#   run.sh build DIR      compile "Dev Buddy Trial.app" into DIR
#   run.sh try DIR        open it, past the first-launch start; the stack is ⌃⌘V
#   run.sh live DIR       a masked paste from copy to clipboard, checked; a few windows show for ten seconds
#   run.sh pictures DIR   the settings page with made-up counts, the stack with a made-up secret, into DIR/pictures
# OPT=-Onone compiles faster. The trial changes the real keyboard only once its switch is on.
set -euo pipefail
here=${0:A:h}; first=${here:h}/FirstRun/run.sh; do=${1:-}; out=${2:-}
[[ -n "$out" ]] || { sed -n 2,9p "$0"; exit 2; }
out=${out:A}; home="$out/home"; bin="$out/Dev Buddy Trial.app/Contents/MacOS/DevBuddyTrial"; id=local.devtools.first-run-trial
case "$do" in
build) mkdir -p "$out"; TRY="$here/try/main.swift" "$first" build "$out" ;;
try)
  osascript -e 'quit app id "'$id'"' 2>/dev/null || true
  "$first" try "$out"; sleep 2; osascript -e 'quit app id "'$id'"' 2>/dev/null || true; sleep 1   # its folders are ready now
  defaults write $id setupShown -bool true; defaults write $id appLanguage vi; defaults write $id start.simple -bool false
  open "$out/Dev Buddy Trial.app" ;;
live) CFFIXED_USER_HOME="$home" "$bin" --live -setupShown YES -start.simple NO -typing.language NO -clip.clearOnLock NO ;;
pictures)
  mkdir -p "$out/pictures"
  data="$home/Library/Application Support/Dev Tools/usage"; mkdir -p "$data"
  python3 - "$data/$(date +%Y-%m).jsonl" <<'PY'
import json, sys, time
t = int(time.time() * 1000) - 3_600_000
telex, abc = "com.apple.inputmethod.VietnameseIM.VietnameseSimpleTelex", "com.apple.keylayout.ABC"
rows = [{"e": "lang.auto", "app": "com.apple.Terminal", "to": abc}] * 214 + [{"e": "lang.manual", "app": "com.google.Chrome", "to": telex, "corrected": True, "early": True}] * 6 \
    + [{"e": "paste.secret", "place": "chat", "masked": True, "count": 1}] * 9
open(sys.argv[1], "w").write("".join(json.dumps({"t": t + i, **r}) + "\n" for i, r in enumerate(rows)))
PY
  telex=com.apple.inputmethod.VietnameseIM.VietnameseSimpleTelex abc=com.apple.keylayout.ABC
  memory="{\"learned\":{\"com.google.Chrome\":\"$telex\",\"com.apple.Notes\":\"$telex\",\"com.apple.Terminal\":\"$abc\"},\"rules\":{\"com.apple.Terminal\":{\"always\":{\"_0\":\"$abc\"}},\"com.apple.Safari\":{\"leave\":{}}},\"usual\":\"$telex\"}"
  hex=$(print -rn -- "$memory" | xxd -p | tr -d '\n')
  "$bin" --masks "$out/pictures"; "$bin" --own "$out/pictures"
  for lang in vi en; do for look in light dark; do for on in YES NO; do
    [[ $on == NO && ( $lang == en || $look == dark ) ]] && continue
    CFFIXED_USER_HOME="$home" "$bin" --probe-tab clipset "$out/pictures/settings-$lang-$look-$on.png" -look $look -appLanguage $lang -setupShown YES -typing.language $on -typing.languageMemory "<$hex>" > "$out/pictures/settings-$lang-$look-$on.txt" &
  done; done; done
  for size in 1040x1620 560x1700; do
    CFFIXED_USER_HOME="$home" "$bin" --probe-tab clipset "$out/pictures/settings-whole-$size.png" -probe.width ${size%x*} -probe.height ${size#*x} -look light -appLanguage vi -setupShown YES -typing.language YES -typing.languageMemory "<$hex>" > "$out/pictures/settings-whole-$size.txt" &
  done; wait ;;
*) sed -n 2,9p "$0"; exit 2 ;;
esac
