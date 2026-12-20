#!/bin/zsh
# Measures how much memory the installed Dev Buddy uses, state by state, and prints one table (MB, physical footprint,
# as Activity Monitor shows it). The panel opens and closes on screen while it runs: leave the Mac alone for ~4 minutes.
#   measure-memory.sh             everything, starting from a fresh launch of the app
#   measure-memory.sh --no-restart  same, without quitting the running app first (no "rest" row)
# The app's "Keep this window in memory" setting and its keep time are put back as they were at the end.
set -euo pipefail
here=${0:A:h}
app="$HOME/Applications/Dev Buddy.app"
domain=local.devtools.menubar
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -O -o "$tmp/memread" "$here/Tests/Memory/memread.swift"

# Settings to put back.
keep_was=$(defaults read $domain keepPanelReady 2>/dev/null || echo absent)
minutes_was=$(defaults read $domain keepPanelMinutes 2>/dev/null || echo absent)
restore() {
  if [[ $keep_was == absent ]]; then defaults delete $domain keepPanelReady 2>/dev/null || true
  else defaults write $domain keepPanelReady -bool $([[ $keep_was == 1 ]] && echo true || echo false); fi
  if [[ $minutes_was == absent ]]; then defaults delete $domain keepPanelMinutes 2>/dev/null || true
  else defaults write $domain keepPanelMinutes -int $minutes_was; fi
  rm -rf "$tmp"
}
trap restore EXIT

pid() { pgrep -x DevTools | head -1; }
close_panel() { open -a Finder; }
row() {   # row <state>: one line of the table
  "$tmp/memread" "$(pid)" | awk -v s="$1" '
    / DevTools$/ {a+=$2; next} /WebContent/ {w+=$2; next} /WebKit.GPU/ {g+=$2; next} /Networking/ {n+=$2; next}
    /^TOTAL/ {t=$2; next} {o+=$2}
    END {printf "| %-14s | %6.1f | %10.1f | %5.1f | %5.1f | %5.1f | %6.1f |\n", s, a, w, g, n, o, t}'
}
cpu() { "$tmp/memread" "$(pid)" cpu | awk '/WebContent/ {c+=$2} END {printf "%.3f", c}'; }

if [[ "${1:-}" != "--no-restart" ]]; then
  pkill -x DevTools 2>/dev/null || true
  sleep 1
  open "$app"
  sleep 10
fi
[[ -n "$(pid)" ]] || { echo "Dev Buddy is not running" >&2; exit 1; }

print "| State          |    App | WebContent |   GPU |   Net | Other |  Total |"
print "|----------------|--------|------------|-------|-------|-------|--------|"
[[ "${1:-}" == "--no-restart" ]] || row rest

defaults write $domain keepPanelReady -bool true
defaults write $domain keepPanelMinutes -int 1
for tab in ts json enc chain gen sys ports health clip-settings now; do
  open "devtools://$tab"; sleep 5; row "open $tab"
done

# CPU of the page while it sits on the JSON tab, and while it is closed but kept.
open "devtools://json"; sleep 3
c0=$(cpu); sleep 10; c1=$(cpu)
close_panel; sleep 20
row closed-keep
c2=$(cpu); sleep 10; c3=$(cpu)
# Past the keep time (1 minute here).
sleep 70
row keep-expired

defaults write $domain keepPanelReady -bool false
open "devtools://ts"; sleep 5
close_panel; sleep 25
row closed-drop

print
printf "WebContent CPU, 10 s idle on the JSON tab: %.3f s\n" $(( c1 - c0 ))
printf "WebContent CPU, 10 s closed but kept:     %.3f s\n" $(( c3 - c2 ))
node_pid=$(launchctl list io.github.archi-ai-labs.now-dash 2>/dev/null | awk -F'[ ;]+' '/"PID"/ {print $(NF-1)}' || true)
if [[ -n "$node_pid" ]]; then
  node_child=$(pgrep -P "$node_pid" node | head -1 || true)
  [[ -n "$node_child" ]] && "$tmp/memread" "$node_child" | awk '/^TOTAL/ {printf "NOW server Node: %.1f MB\n", $2}'
fi
