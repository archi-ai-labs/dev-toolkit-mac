#!/bin/zsh
# get.sh from end to end, with made-up releases and made-up apps in a folder of its own: nothing here touches the installed
# app, its data or its services. The apps are a program that only sleeps and has no window. Every case runs at the same time,
# each with a bundle id of its own. About 30 seconds. Deletes nothing: the folder is a small one in macOS's temporary folder.
#   Tests/update-test.sh            the get.sh of this folder, and those of the released versions (their git tags)
# What cannot be made up without the project's key is the good signature: the copies under test ask for the made-up bundle
# id only. The real check is proven by the untouched get.sh, which has to refuse these apps.
set -uo pipefail
root=${0:A:h:h:h:h}
tmp=$(mktemp -d -t dev-buddy-update-test) && tmp=${tmp:A} && [[ -d "$tmp" ]] || exit 1
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
web=
cleanup() {
  [[ -z "$web" ]] || kill $web 2>/dev/null
  pkill -f "^$tmp/.*/Contents/MacOS/DevTools\$" 2>/dev/null
  for a in $tmp/*/home/*.app(N); do "$lsregister" -u "$a" 2>/dev/null; done
  hdiutil detach -quiet "$tmp/small" 2>/dev/null
}
trap cleanup EXIT

cat > "$tmp/app.c" <<'C'
#include <unistd.h>
int main(void) {
#ifdef CRASH
  *(volatile int *)0 = 1;
#endif
  for (;;) sleep(60);
}
C
mkdir "$tmp/bin"
cc -w "$tmp/app.c" -o "$tmp/bin/good" && cc -w -DCRASH "$tmp/app.c" -o "$tmp/bin/crash" && print junk > "$tmp/bin/junk" && chmod +x "$tmp/bin/junk" || exit 1

# app PATH ID VERSION PROGRAM [FILE]: a made-up Dev Buddy, with FILE inside it.
app() {
  mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"; cp "$tmp/bin/$4" "$1/Contents/MacOS/DevTools"
  [[ -z "${5:-}" ]] || cp "$5" "$1/Contents/Resources/"
  print -r -- '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>'$2'</string><key>CFBundleExecutable</key><string>DevTools</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/><key>CFBundleShortVersionString</key><string>'$3'</string></dict></plist>' > "$1/Contents/Info.plist"
  codesign --force -s - "$1" 2>/dev/null
}
# release CASE VERSION PROGRAM [ID] [FILE]: its download, checksum and place in the list.
release() {
  local d="$tmp/$1/devtools--v$2" z="Dev-Buddy-$2.zip"; mkdir -p "$d" "$tmp/$1/make"
  app "$tmp/$1/make/Dev Buddy.app" "${4:-local.devtools.trial.$1}" $2 $3 "${5:-}"
  ditto -c -k --keepParent "$tmp/$1/make/Dev Buddy.app" "$d/$z"; (cd "$d" && shasum -a 256 "$z" > "$z.sha256")
  print -r -- '[{"tag_name":"v9.0.0","assets":[]},{"tag_name":"devtools--v'$2'","assets":[{"browser_download_url": "'${base:-file://$tmp}/$1/devtools--v$2/$z'"}]}]' > "$tmp/$1/releases.json"
}
version() { plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" 2>/dev/null; }
alive() { pgrep -f "^$1/Contents/MacOS/DevTools\$" >/dev/null; }
stop_app() { pkill -f "^$1/Contents/MacOS/DevTools\$"; }
# get SCRIPT: runs it for the made-up app of the case $c.
get() {
  sed -e "s/local bundle_id=.*/local bundle_id=local.devtools.trial.$c/" -e 's/ and certificate leaf = H\\"$certificate\\"//' "$1" > "$tmp/$c/get.sh"
  if grep -q 'certificate leaf = H' "$tmp/$c/get.sh"; then print "the copy under test still asks for the certificate" > "$tmp/$c/log"; return 99; fi
  run "$tmp/$c/get.sh"
}
run() { DEVTOOLS_RELEASES="${list:-file://$tmp/$c/releases.json}" DEVTOOLS_APP="$h" DEVTOOLS_SUPPORT="$tmp/$c/support" zsh "$1" > "$tmp/$c/log" 2>&1; }
# start CASE [VERSION]: the app that is there before.
start() {
  c=$1; h="$tmp/$c/home/Dev Buddy.app"; mkdir -p "$tmp/$c/home" "$tmp/$c/support"
  app "$h" local.devtools.trial.$c ${2:-1.38.0} good; open "$h"
  for _ in {1..150}; do if alive "$h"; then return; fi; sleep 0.1; done
  print "FAIL $c: the made-up app did not open"
}
check() { if eval "$1"; then print "ok $2"; else print "FAIL $2 (exit ${r:-?}, $(version "$h")) $(tail -2 "$tmp/$c/log" 2>/dev/null)"; fi }
kept='$(version $h) == 1.38.0'

# --- the cases -------------------------------------------------------------------------------------------------------
new="$root/get.sh"
t_first() { c=first; h="$tmp/$c/home/Dev Buddy.app"; mkdir -p "$tmp/$c"; release $c 1.39.0 good; get "$new"; r=$?
  check '[[ $r == 0 && $(version $h) == 1.39.0 && ! -e "$tmp/$c/support" ]] && alive $h' "a first install opens it and leaves nothing else"; }
t_update() { start update; release $c 1.39.0 good; get "$new"; r=$?
  check '[[ $r == 0 && $(version $h) == 1.39.0 && $(version "$tmp/$c/support/Previous version") == 1.38.0 && ! -e "$tmp/$c/support/update-failed" ]] && alive $h' "an update keeps the version before it"; }
t_crash() { start crash; release $c 1.39.0 crash; get "$new"; r=$?; sleep 1
  check "[[ \$r == 1 && $kept"' && "$(<"$tmp/$c/support/update-failed")" == "1.39.0 open" ]] && alive $h' "a version that crashes at the start is taken back"; }
t_junk() { start junk; release $c 1.39.0 junk; get "$new"; r=$?; sleep 1
  check "[[ \$r == 1 && $kept ]] && alive \$h" "a version macOS cannot open is taken back"; }
t_quit() { start quit; release $c 1.39.0 good
  { for _ in {1..400}; do if [[ $(version $h) == 1.39.0 ]] && alive $h; then break; fi; sleep 0.1; done; sleep 1; print line >> "$tmp/$c/support/quit.log"; stop_app $h } &
  get "$new"; r=$?
  check '[[ $r == 0 && $(version $h) == 1.39.0 ]]' "quitting the new version right away is not a failure"; }
t_sum() { start sum; release $c 1.39.0 good; print "0000  x" > "$tmp/$c/devtools--v1.39.0/Dev-Buddy-1.39.0.zip.sha256"; get "$new"; r=$?
  check "[[ \$r == 4 && $kept ]] && alive \$h" "a wrong checksum changes nothing"; }
t_signer() { start signer; release $c 1.39.0 good local.someone.else; get "$new"; r=$?
  check "[[ \$r == 4 && $kept ]] && alive \$h" "an app of somebody else changes nothing"; }
t_real() { start real; release $c 1.39.0 good local.devtools.menubar; run "$new"; r=$?
  check "[[ \$r == 4 && $kept ]] && alive \$h" "the untouched get.sh refuses an app without the project's certificate"; }
t_folder() { start folder; release $c 1.39.0 good; chmod 555 "$tmp/$c/home"; get "$new"; r=$?; chmod 755 "$tmp/$c/home"
  check "[[ \$r == 5 && $kept ]] && alive \$h && ! grep -q Downloading \"\$tmp/\$c/log\"" "a folder that may not be written to is said before the download"; }
t_offline() { start offline; list=http://127.0.0.1:9/ get "$new"; r=$?; check '[[ $r == 3 ]] && alive $h' "no network"; }
t_limit() { start limit; DEVTOOLS_PAGES=$http/limit list=$http/limit get "$new"; r=$?; check '[[ $r == 7 ]] && alive $h' "GitHub refuses"; }
t_feed() { start feed; release $c 1.39.0 good; local p="$tmp/$c/pages"; mkdir -p "$p/releases/download"; mv "$tmp/$c/devtools--v1.39.0" "$p/releases/download/"
  for v in v9.0.0 devtools--v1.39.0 devtools--v1.38.0; do print -r -- '<link rel="alternate" type="text/html" href="https://github.com/x/y/releases/tag/'$v'"/>'; done > "$p/releases.atom"
  DEVTOOLS_PAGES="file://$p" list=$http/limit get "$new"; r=$?
  check '[[ $r == 0 && $(version $h) == 1.39.0 ]] && alive $h' "GitHub refuses the list: the newest version is found on its website"; }
t_gone() { start gone; release $c 1.39.0 good; DEVTOOLS_VERSION=1.40.0 get "$new"; r=$?
  check "[[ \$r == 6 && $kept ]] && alive \$h" "only the version that was offered is installed"; }
talking() { mkdir -p "$tmp/$c/talk"; DEVTOOLS_TALK="$tmp/$c/talk" DEVTOOLS_PID=$1 DEVTOOLS_VERSION=1.39.0 get "$new"; }
step_is() { for _ in {1..200}; do if [[ "$(cat "$tmp/$c/talk/step" 2>/dev/null)" == $~1 ]]; then return 0; fi; sleep 0.1; done; return 1; }
t_gate() { start gate; release $c 1.39.0 good; talking $$ & j=$!
  check "step_is ready && sleep 1 && [[ $kept ]] && alive \$h" "it waits for the app"
  touch "$tmp/$c/talk/go"; wait $j; r=$?
  check '[[ $r == 0 && $(version $h) == 1.39.0 && ! -e "$tmp/$c/talk" ]]' "and goes on when the app says so"; }
t_orphan() { start orphan; release $c 1.39.0 good; sleep 4 & talking $!; r=$?
  check "[[ \$r == 1 && $kept ]]" "the app was quit meanwhile: nothing is installed later"; }
t_cancel() { start cancel; base=$http/slow release $c 1.39.0 good; mkdir -p "$tmp/$c/tmp"; TMPDIR="$tmp/$c/tmp" talking $$ & j=$!
  check 'step_is "download *" && sleep 1 && [[ -s "$(sed "s/^download //" "$tmp/$c/talk/step")" ]]' "the file being downloaded can be measured"
  p=$(pgrep -f "^zsh $tmp/$c/get.sh" | head -1); kill $p; pkill -P $p; wait $j; r=$?
  check "[[ \$r != 0 && $kept && -z \"\$(ls \"\$tmp/\$c/tmp\")\" ]] && alive \$h" "cancelled half-way: nothing changed, nothing left behind"; }
# An app of 12 MB and a disk of 9 MB, once for the download and once for the app.
t_full() { start full; dd if=/dev/urandom of="$tmp/big" bs=1m count=12 2>/dev/null; release $c 1.39.0 good "" "$tmp/big"
  mkdir -p "$tmp/small"; hdiutil create -quiet -size 9m -fs HFS+ -volname small "$tmp/small.dmg" && hdiutil attach -quiet -nobrowse -mountpoint "$tmp/small" "$tmp/small.dmg" || { print "FAIL no small disk"; return }
  mkdir "$tmp/small/t"; TMPDIR="$tmp/small/t" get "$new"; r=$?
  check "[[ \$r == 8 && $kept ]] && alive \$h" "no room for the download"
  stop_app $h; ditto "$h" "$tmp/small/Dev Buddy.app"; h="$tmp/small/Dev Buddy.app"; open $h; sleep 1; run "$tmp/$c/get.sh"; r=$?; sleep 1
  check "[[ \$r == 5 && $kept"' && "$(<"$tmp/$c/support/update-failed")" == "1.39.0 space" ]] && alive $h' "no room for the app: the version before is back"
  stop_app $h; "$lsregister" -u "$h"; sleep 0.5; }
# Apps already out there: the released get.sh, word for word but for the made-up id, on this kind of release.
t_old() { git -C "$root" show devtools--v$1:get.sh > "$tmp/$1.sh" 2>/dev/null || { print "ok $1 skipped: its tag is not here"; return }
  start old${1//./} $1; release $c 1.39.0 good; get "$tmp/$1.sh"; r=$?; sleep 1
  if ! alive $h; then open "$h"; sleep 1; fi   # up to 1.38 it opens once, and macOS may start nothing: then the person opens it
  check '[[ $r == 0 && $(version $h) == 1.39.0 ]] && alive $h' "$1 updates itself with its own get.sh"; }

cat > "$tmp/web.py" <<'PY'
import http.server, sys, time
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/limit'): self.send_response(403); self.end_headers(); return
        self.send_response(200); self.send_header('Content-Length', '9000000'); self.end_headers()
        try:
            while True: self.wfile.write(b'0' * 20000); self.wfile.flush(); time.sleep(.1)
        except OSError: pass
    def log_message(self, *a): pass
s = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H); print(s.server_port, flush=True); s.serve_forever()
PY
python3 -I "$tmp/web.py" > "$tmp/port" & web=$!
for _ in {1..50}; do if [[ -s "$tmp/port" ]]; then break; fi; sleep 0.1; done
http="http://127.0.0.1:$(<"$tmp/port")"

typeset -a jobs_=()
for t in first update crash junk quit sum signer real folder offline limit feed gone gate orphan cancel full; do ( t_$t ) > "$tmp/$t.out" 2>&1 & jobs_+=($!); done
for v in 1.27.0 1.30.0 1.35.0 1.38.0; do ( t_old $v ) > "$tmp/old$v.out" 2>&1 & jobs_+=($!); done
wait $jobs_
expected=24
cat "$tmp"/*.out | grep -v '^ok'
good=$(cat "$tmp"/*.out | grep -c '^ok')
if (( good == expected )); then echo "OK — $good update checks passed"; else echo "update: $good of $expected passed ($tmp)"; exit 1; fi
