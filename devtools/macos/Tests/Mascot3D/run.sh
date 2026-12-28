#!/bin/zsh
# Compares today's 2D buddy with the same robot in 3D. Never touches the installed app: its own small window comes and goes at
# the bottom left of the screen, under its own bundle ids.
#   run.sh build DIR           compile into DIR and draw the 3D loop into pictures
#   run.sh round DIR FILE 1    half of the cases once, in a new random order, about a minute; then the same with 2 for the rest
#   run.sh try DIR [archi]     the app's solid characters on their own, to play with; right-click to choose and to close
#   run.sh table FILE          middle value (lowest to highest) of every case, noisy runs left out
set -euo pipefail
here=${0:A:h}; mac=${here:h:h}
case "${1:-}" in
build)
  out=${2:?}; mkdir -p "$out/data" "$out/m"; cp "$here/meter.swift" "$out/m/main.swift"
  [[ -f "$out/data/robot.mesh" ]] || gunzip -c "$here/robot.mesh.gz" > "$out/data/robot.mesh"
  src=("$mac"/Lang.swift "$mac"/Tools/SupportFolder.swift "$mac"/Stats/EaseOff.swift "$mac"/Stats/Trend.swift "$mac"/Stats/Stats.swift "$mac"/Buddy/Buddy{Face,Antics,Emote,Pen,Cast,Art,Knacks,3D,Cat3D,Archi,Bolt}.swift "$here/main.swift")
  for kind in flat live; do
    app="$out/$kind.app/Contents"; mkdir -p "$app/MacOS"
    print -r -- "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>local.devtools.mascot-trial.$kind</string><key>CFBundleExecutable</key><string>bench</string><key>LSUIElement</key><true/></dict></plist>" > "$app/Info.plist"
  done
  jobs_=()
  swiftc -O -target arm64-apple-macos26.0 -o "$out/flat.app/Contents/MacOS/bench" $src & jobs_+=($!)
  swiftc -O -D LIVE -target arm64-apple-macos26.0 -o "$out/live.app/Contents/MacOS/bench" $src "$here/Live.swift" & jobs_+=($!)
  swiftc -O -o "$out/meter" "$mac/Stats/Sensors.swift" "$out/m/main.swift" & jobs_+=($!)
  for j in $jobs_; do wait $j; done   # by process: a job that already ended has no %number
  "$out/live.app/Contents/MacOS/bench" bake "$out/data"; "$out/live.app/Contents/MacOS/bench" compare "$out/data" ;;
round)
  out=${2:?}; file=${3:?}; part=${4:-1}
  all=("empty still" {flat,frames,shared,live}" "{still,breathing,moving})
  # A new order each round, kept for its second half.
  [[ $part == 1 ]] && print -l $all | sort -R > "$out/order"
  for c in ${(f)"$( [[ $part == 1 ]] && sed -n 1,7p "$out/order" || sed -n '8,$p' "$out/order")"}; do
    kind=${c% *}; app=flat; [[ $kind == live ]] && app=live
    before=$("$out/meter" quiet 2)   # the Mac without the window, right before
    "$out/$app.app/Contents/MacOS/bench" ${=c} 6 "$out/data" > "$out/rate" & pid=$!
    sleep 1.4   # started, drawn, settled
    m=$("$out/meter" $pid 4); wait $pid
    print -r -- "$c $(<"$out/rate") $m $before" >> "$file"
  done ;;
try)
  # The app's solid characters with its real movement: the files of the Buddy test suite, without the tests.
  out=${2:?}; app="$out/Cat 3D.app/Contents"; mkdir -p "$app/MacOS"
  files=(${(f)"$(sed -n '/run-buddy-tests/,/Buddy\/main.swift/p' "$mac/build.sh" | grep -oE '"\$here"/[A-Za-z0-9/]+\.swift' | sed "s|\"\$here\"|$mac|")"})
  # The number build.sh would give it, and the commit.
  v=$(sed -nE 's/^version="?([0-9.]+)"?.*/\1/p' "$mac/build.sh" | head -1); n=$(git -C "$mac" rev-list --count "devtools--v$v..HEAD" 2>/dev/null || echo 0)
  v="${v%.*}.$(( ${v##*.} + n )) ($(git -C "$mac" rev-parse --short=7 HEAD)$([[ -z "$(git -C "$mac" status --porcelain --untracked-files=no)" ]] || print +))"
  print -r -- "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>local.devtools.mascot-trial.try</string><key>CFBundleName</key><string>Cat 3D</string><key>CFBundleShortVersionString</key><string>$v</string><key>CFBundleExecutable</key><string>try</string><key>LSUIElement</key><true/></dict></plist>" > "$app/Info.plist"
  swiftc -O -j4 -target arm64-apple-macos26.0 -o "$app/MacOS/try" "$mac/Lang.swift" $files "$here/try/main.swift"
  open -n "$out/Cat 3D.app" --args "${3:-cat3d}" ;;
table) python3 -I "$here/table.py" "${2:?}" ;;
*) sed -n 2,8p "$0"; exit 2 ;;
esac
