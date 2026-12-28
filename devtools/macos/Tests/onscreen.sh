#!/bin/zsh
# Runs a test that shows windows or takes the keyboard, without getting in the way of whoever is at this Mac.
#   onscreen.sh [--user-agreed] COMMAND…
# It starts only when nobody touched the Mac for ten minutes, or with --user-agreed: pass that only when the person at the Mac just
# said yes to this very run. One at a time on this Mac, for every session and checkout. The first real key press, click or
# movement of the pointer ends the command and all it started; events a test makes for its own windows do not count.
# Never put it on a timer. Exit: the command's, 75 not started, 76 stopped.
set -uo pipefail
agreed=; [[ "${1:-}" == --user-agreed ]] && { agreed=1; shift }
(( $# )) || { sed -n 2,7p "$0"; exit 2 }
zmodload zsh/datetime
lock=${ONSCREEN_LOCK:-$HOME/Library/Caches/dev-buddy-onscreen-test.lock}
if [[ "${ONSCREEN_LOCKED:-}" != "$PPID" ]]; then   # lockf holds it for as long as it runs, also when this is killed
  ONSCREEN_LOCKED=$$ exec lockf -k -s -t 0 "$lock" "$0" ${agreed:+--user-agreed} "$@" || exit 75
fi
# Seconds since the last real input. (ONSCREEN_IDLE: a file with that number, for Tests/onscreen-test.sh.)
idle() {
  if [[ -n "${ONSCREEN_IDLE:-}" ]]; then cat "$ONSCREEN_IDLE"; else
    ioreg -c IOHIDSystem -r -d 1 | awk '/"HIDIdleTime"/ { printf "%.2f\n", $3 / 1e9; found = 1; exit } END { if (!found) print 0 }'
  fi
}
need=600
if [[ -n "$agreed" ]]; then
  need=3; print "Starts once the keyboard and the mouse are left alone for 3 seconds."
  for i in {1..60}; do (( $(idle) >= need )) && break; sleep 0.5; done
fi
now=$(idle)
if (( now < need )); then print -u2 "not started: somebody used this Mac ${now%.*} s ago (it takes $need s without)"; exit 75; fi
export ONSCREEN_OK=1
from=$EPOCHREALTIME
perl -e 'setpgrp; exec @ARGV or exit 127' -- "$@" &   # a process group of its own, so that all of it can be ended
run=$!
trap 'kill -TERM -- -$run 2>/dev/null; exit 76' INT TERM HUP
while kill -0 $run 2>/dev/null; do
  if (( $(idle) < EPOCHREALTIME - from - 0.3 )); then
    kill -TERM -- -$run 2>/dev/null; sleep 0.3; kill -KILL -- -$run 2>/dev/null   # its windows go, macOS gives the keyboard back
    print -u2 "stopped: somebody is using this Mac"; exit 76
  fi
  sleep 0.15
done
wait $run
