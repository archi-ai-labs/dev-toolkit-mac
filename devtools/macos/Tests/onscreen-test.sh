#!/bin/zsh
# Tests/onscreen.sh with a made-up idle time and a lock of its own. Shows nothing.
set -u
run=${0:A:h}/onscreen.sh; dir=$(mktemp -d); bad=0; n=0
export ONSCREEN_IDLE=$dir/idle ONSCREEN_LOCK=$dir/lock
check() { (( n++ )); if [[ "$1" != "$2" ]]; then print "FAIL: $3 (got $1, not $2)"; (( bad++ )); fi }
print 599 > $dir/idle; $run touch $dir/a 2>/dev/null; check $? 75 "used in the last ten minutes: refused"
[[ -e $dir/a ]]; check $? 1 "and nothing was started"
print 700 > $dir/idle; $run touch $dir/a; check $? 0 "idle: it runs"; [[ -e $dir/a ]]; check $? 0 "the command ran"
$run zsh -c 'exit 5'; check $? 5 "the command's own exit"
print 5 > $dir/idle; $run --user-agreed touch $dir/b >/dev/null; check $? 0 "agreed: no ten minutes"
print 700 > $dir/idle
$run zsh -c "sleep 30 & print \$! > $dir/child; wait" 2>/dev/null & first=$!
for i in {1..50}; do [[ -s $dir/child ]] && break; sleep 0.1; done
$run true 2>/dev/null; check $? 75 "one at a time"
sleep 0.8; print 0 > $dir/idle; wait $first; check $? 76 "a real key or movement stops it"
sleep 0.1; kill -0 $(<$dir/child) 2>/dev/null; check $? 1 "with all it started"
print 700 > $dir/idle; $run true; check $? 0 "and the next one may run"
(( bad )) && exit 1; print "OK — $n on-screen guard checks passed"
