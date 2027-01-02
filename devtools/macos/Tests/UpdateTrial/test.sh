#!/bin/zsh
# Presses the buttons of the trial (main.swift) by itself, off screen: check, download, cancel, wait, install, reopen. Five
# made-up worlds at the same time, about 40 seconds, up to three minutes on a busy Mac. Deletes nothing: they stay in macOS's temporary folder.
set -uo pipefail
here=${0:A:h}
tmp=$(mktemp -d -t dev-buddy-update-trial) && tmp=${tmp:A} || exit 1
trap 'pkill -f "^$tmp/.*/Contents/MacOS/DevTools\$"; for a in $tmp/*/home/*.app(N); do /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$a"; done' EXIT
# world NAME LINES-THE-LOG-MUST-HOLD-IN-ORDER... with the presses on stdin
world() {
  local n=$1 d="$tmp/$1"; shift
  "$here/make.sh" "$d" local.devtools.trial.update.$n.$$ > "$tmp/$n.make" 2>&1 || { cat "$tmp/$n.make"; return 1; }
  cat > "$d/support/press"; touch "$d/support/quiet"
  if [[ $n == source ]]; then plutil -insert TrialSource -bool YES "$d/home/Dev Buddy.app/Contents/Info.plist"; codesign --force -s - "$d/home/Dev Buddy.app" 2>/dev/null; fi
  open -g "$d/home/Dev Buddy.app"
  for _ in {1..900}; do if [[ ! -s "$d/support/press" ]]; then break; fi; sleep 0.2; done
  sleep 0.5
  local at=1 want bad=
  local -a lines=("${(@f)$(<"$d/support/log")}")
  for want; do
    while (( at <= $#lines )) && [[ "$lines[at]" != *$want* ]]; do (( at++ )); done
    if (( at > $#lines )); then bad=1; print "FAIL $n: “$want” did not come, or not in this order"; break; fi
    (( at++ ))
  done
  if [[ -n "$bad" ]]; then print -l -- "${(@)lines/#/  }"; print -r -- "  left: $(<"$d/support/press")"; else print "ok $n"; fi
}
world whole "open 1.38.0 -" "checking" "idle network" "says Chưa kiểm tra được" "idle limit" "says Chưa kiểm tra được | Mạng này" "says Có bản 1.39.0 | Bấm một nút" \
  "act cancel" "says Có bản 1.39.0" "downloading part" "ready holds" "says 1.39.0 đã tải xong | Terminal đang chạy npm" "ready holds later" "act install" "says 1.39.0 đã tải xong | Terminal" "act force" "restarting" \
  "open 1.39.0 news" "says Đã lên 1.39.0 | Bấm một nút" "checking" "says Đang dùng bản mới nhất" <<'P' > "$tmp/1.out" 2>&1 &
=net off
check
?Chưa kiểm tra được | GitHub không trả lời
=net limit
check
?Mạng này
=net ok
check
?Có bản 1.39.0
=terminal 1
get
?Đang tải
cancel
?Có bản 1.39.0
get
?1.39.0 đã tải xong | Terminal đang chạy npm
later
?Khi cài
install
?Terminal đang chạy
force
?Đã lên 1.39.0
check
?Đang dùng bản mới nhất
P
world crash "open 1.38.0 -" "restarting" "open 1.38.0 news" "says Đã quay về 1.38.0 | Chưa lên được 1.39.0. Bản mới không mở được" "restarting" "open 1.39.0 news" "says Đã lên" <<'P' > "$tmp/2.out" 2>&1 &
=build crash
check
get
?Đã quay về 1.38.0
=build good
get
?Đã lên 1.39.0
P
world damaged "idle check" "says Chưa cài được 1.39.0 | File tải về" "idle gone" "says Chưa cài được 1.39.0 | Bản này không còn" "says Đang dùng bản mới nhất" <<'P' > "$tmp/3.out" 2>&1 &
=build sum
check
get
?Chưa cài được 1.39.0
=build none
get
?không còn trên GitHub
check
?Đang dùng bản mới nhất
P
world source "says Bản phát hành mới nhất là 1.39.0 | App này build từ mã nguồn" <<'P' > "$tmp/4.out" 2>&1 &
check
?Bản phát hành mới nhất là 1.39.0
P
world busy "checking" "says Có bản 1.39.0" "downloading" "restarting" "open 1.39.0 news" "says Đã lên 1.39.0" <<'P' > "$tmp/5.out" 2>&1 &
=net busy
check
?Có bản 1.39.0
get
?Đã lên 1.39.0
P
wait
cat "$tmp"/*.out | grep -v '^ok'
if (( $(cat "$tmp"/*.out | grep -c '^ok') == 5 )); then echo "OK — updating from the button to the new version, 5 worlds"; else echo "updating failed ($tmp)"; exit 1; fi
