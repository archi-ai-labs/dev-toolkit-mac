#!/bin/zsh
# Installs or updates Dev Buddy (called Dev Tools until 1.18) from the prebuilt download. No Xcode needed.
#   curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
#
# Downloads the newest release, checks its checksum and that it is signed by this project's certificate, puts
# "Dev Buddy.app" in ~/Applications and opens it. Asks for no password and writes nothing else: the background
# services are switched on later, from inside the app (Settings › About lists them).
# When it replaces a version, that one is kept in ~/Library/Application Support/Dev Tools/Previous version, and put back
# when the new one does not open.
#
# The app carries a copy of this file and runs it for Settings › About › Download and install, with these set:
#   DEVTOOLS_APP      where the app is
#   DEVTOOLS_VERSION  the version that was offered: that one is installed, or none
#   DEVTOOLS_TALK     a folder the two talk through. This script writes how far it is to "step": "download FILE", "verify",
#                     "ready", "replace". After "ready" it waits for the app to make the file "go", and gives up when the app
#                     (DEVTOOLS_PID) is gone. Until then it can be stopped with SIGTERM and has changed nothing.
# Exit codes the app reads: 3 network, 4 checksum or signature, 5 folder not writable, 6 that version is gone, 7 GitHub
# refused (too many questions), 8 disk full, 1 anything else. What fails after the app was closed is written to
# "update-failed" next to the kept version, for the app that comes back: "VERSION REASON".
#
# Apps already out there run their own older copy of this file: the names of the downloads and what is in them must stay.
#
# The app is not notarized by Apple: the certificate check below stands in for that.
set -euo pipefail
zmodload zsh/datetime

main() {
  local repo="archi-ai-labs/dev-toolkit-mac"
  local bundle_id="local.devtools.menubar"
  local certificate="ff805519d4b36dc03a99d78cca66aba341d83b5d"   # SHA-1 of the release certificate, see package.sh
  local releases="${DEVTOOLS_RELEASES:-https://api.github.com/repos/$repo/releases?per_page=30}"   # tests point it at a file
  local pages="${DEVTOOLS_PAGES:-https://github.com/$repo}"   # the website, asked when the address above refuses; tests too
  local app="${DEVTOOLS_APP:-$HOME/Applications/Dev Buddy.app}"
  local support="${DEVTOOLS_SUPPORT:-$HOME/Library/Application Support/Dev Tools}"
  local previous="$support/Previous version"
  talk="${DEVTOOLS_TALK:-}"   # like work, not local: the EXIT trap reads it after main is over
  local uid=$(id -u)
  # The app was "Dev Tools.app" until 1.18. An update started from that copy, or a fresh install next to it, moves it to
  # the new name: same bundle id and signature, so permissions and keys stay. Older downloads are still named Dev-Tools.
  local old=
  if [[ "${app:t}" == "Dev Tools.app" ]]; then old="$app"; app="${app:h}/Dev Buddy.app"
  elif [[ -d "${app:h}/Dev Tools.app" ]]; then old="${app:h}/Dev Tools.app"; fi

  stop() { print -u2 "Dev Buddy was not installed. $1"; exit ${2:-1}; }
  step() { [[ -z "$talk" ]] || { print -r -- "$1" > "$talk/step.new" && mv -f "$talk/step.new" "$talk/step"; } }
  # An app that was opened a moment ago cannot be written to until macOS has looked at it, so a no is asked again.
  writable() {
    for _ in {1..50}; do
      if [[ ( ! -d "${app:h}" || -w "${app:h}" ) && ( ! -d "$app" || -w "$app" ) ]]; then return 0; fi
      sleep 0.1
    done
    stop "${app:h} cannot be written to." 5
  }
  # curl's own reasons: 22 GitHub answered with an error, 23 the file could not be written.
  fetched() {
    case $1 in
      22) stop "GitHub refused to answer: too many questions came from this network. Try again in an hour, or now over another network, such as a phone's hotspot." 7 ;;
      23) stop "There is not enough free space on this Mac." 8 ;;
      *) stop "$2" 3 ;;
    esac
  }
  # The app's own process, by the path it was started from, in the two ways that path can be written.
  running() {
    local p; for p in "$1" "${1:A}"; do
      pgrep -a -f "^$(print -r -- "$p" | sed 's/[][(){}.*+?^$|\\]/\\&/g')/Contents/MacOS/DevTools\$" && return 0
    done; return 1
  }
  # Asks it to quit and waits; after ten seconds it is ended. Sets `was_open`.
  close_app() {
    local pids; pids=$(running "$1") || return 0
    was_open=1
    kill ${(f)pids} 2>/dev/null || true
    for _ in {1..100}; do running "$1" >/dev/null || return 0; sleep 0.1; done
    kill -9 ${(f)pids} 2>/dev/null || true
    sleep 0.3
  }

  [[ "$(uname -m)" == arm64 ]] || stop "This Mac has an Intel chip; Apple Silicon (M1 or later) is needed."
  local macos=$(sw_vers -productVersion)
  (( ${macos%%.*} >= 26 )) || stop "macOS $macos is too old; 26 or later is needed. Update in System Settings › General › Software Update."

  writable   # before 40 MB are fetched for nothing
  work=$(mktemp -d "${TMPDIR:-/tmp}/dev-tools.XXXXXX")
  trap 'rm -rf "$work" ${talk:+"$talk"}' EXIT
  trap 'exit 143' TERM INT HUP

  # A connection that hangs gives up, so the app does not say "Updating…" for ever.
  local -a patience=(--connect-timeout 20 --speed-limit 1000 --speed-time 30)

  # The list is newest first. The repository also releases NOW (v*) and its plugin, so only devtools--v* counts.
  # That address answers only 60 questions an hour from one network, shared by everybody on it. The feed of the website has no
  # such limit: its versions are written down the way the list has them. Only for the real list, or a test that asks for it.
  curl -fsSL $patience "$releases" -o "$work/releases.json" 2>"$work/refused" || {
    local code=$?
    [[ $code == 22 && ( -n "${DEVTOOLS_PAGES:-}" || "$releases" == https://api.github.com/* ) ]] \
      && curl -fsSL $patience "$pages/releases.atom" -o "$work/releases.atom" 2>>"$work/refused" \
      && sed -nE 's|.*href="[^"]*/releases/tag/devtools--v([0-9.]+)".*|"browser_download_url": "'"$pages"'/releases/download/devtools--v\1/Dev-Buddy-\1.zip"|p' "$work/releases.atom" > "$work/releases.json" \
      && [[ -s "$work/releases.json" ]] \
      || { cat "$work/refused" >&2; fetched $code "GitHub could not be reached. Check the network and try again."; }
  }
  local wanted='[^"/]*'
  [[ -z "${DEVTOOLS_VERSION:-}" ]] || wanted=${DEVTOOLS_VERSION//./\\.}
  local url=$(grep -oE '"browser_download_url": *"[^"]*/devtools--v'"$wanted"'/Dev-(Buddy|Tools)-[^"/]*\.zip"' "$work/releases.json" | head -1 | cut -d'"' -f4 || true)
  [[ -n "$url" || -z "${DEVTOOLS_VERSION:-}" ]] || stop "Version $DEVTOOLS_VERSION is not on GitHub any more." 6
  [[ -n "$url" ]] || stop "There is no prebuilt download yet. To build it yourself: https://github.com/$repo#build-from-source"

  print "Downloading ${url:t}…"
  step "download $work/app.zip"
  curl -fL $patience --progress-bar "$url" -o "$work/app.zip" || fetched $? "The download stopped. Try again."
  curl -fsSL $patience "$url.sha256" -o "$work/app.sha256" || fetched $? "The checksum could not be downloaded. Try again."
  step verify
  [[ "$(shasum -a 256 "$work/app.zip" | cut -d' ' -f1)" == "$(cut -d' ' -f1 "$work/app.sha256")" ]] \
    || stop "The download is damaged (checksum differs). Try again." 4

  ditto -x -k "$work/app.zip" "$work/new" || stop "The download could not be unpacked. There may not be enough free space on this Mac." 8
  local new="$work/new/Dev Buddy.app"
  [[ -d "$new" ]] || new="$work/new/Dev Tools.app"
  local signer="identifier \"$bundle_id\" and certificate leaf = H\"$certificate\""
  codesign --verify --deep --strict -R="$signer" "$new" 2>/dev/null || stop "The app is not signed by this project." 4

  mkdir -p "${app:h}" 2>/dev/null || true
  [[ -w "${app:h}" ]] || stop "${app:h} cannot be written to." 5
  writable

  # Started from the app: it says when, for it knows what would stop with it (a program in the terminal, a shared port).
  if [[ -n "$talk" ]]; then
    zmodload zsh/zselect
    step ready
    until [[ -e "$talk/go" ]]; do
      kill -0 "$DEVTOOLS_PID" 2>/dev/null || stop "Dev Buddy was closed before the update." 1
      zselect -t 30 || true
    done
    writable
    step replace
  fi
  services() {
    # Services that were running from the old copy start again on the new one. Nothing is switched on here.
    local now_job="gui/$uid/io.github.archi-ai-labs.now-dash"
    if launchctl print "$now_job" 2>/dev/null | grep -qF "$app/"; then launchctl kickstart -k "$now_job" || true; fi
    # Mac Health runs through a fixed script and needs nothing, except installs from before that script existed.
    if [[ "$(plutil -extract ProgramArguments.0 raw "$HOME/Library/LaunchAgents/local.devtools.mac-health.plist" 2>/dev/null)" == *.app/* ]]; then
      "$app/Contents/MacOS/DevTools" --health install >/dev/null || print -u2 "Mac Health readings did not restart: open Dev Buddy › Mac › Health."
    fi
  }
  # Opens the app and makes sure that it runs, for $1 seconds. Right after the copy before it was closed, macOS often says yes
  # and starts nothing, so it is asked until the app is there. It does not open when macOS starts it in none of five tries, or
  # when it is gone within that time twice without having quit by itself: every ordinary end, an update and a kill included,
  # leaves a line in quit.log, a crash leaves none. An app that opens and then hangs is not noticed.
  opens() {
    local pid said began ended deaths=0
    for _ in {1..5}; do
      began=$EPOCHREALTIME said=1 pid=
      open "$app" && said=0 || sleep 1
      for _ in {1..30}; do pid=$(running "$app" | head -1) || true; if [[ -n "$pid" ]]; then break; fi; sleep 0.1; done
      [[ -n "$pid" ]] || continue
      while kill -0 "$pid" 2>/dev/null; do
        if (( EPOCHREALTIME - began >= $1 )); then return 0; fi
        sleep 0.2
      done
      sleep 0.5
      ended=$(stat -f %Fm "$support/quit.log" 2>/dev/null || print 0)
      if (( ended >= began )); then return 0; fi
      if (( ++deaths >= 2 )); then return 1; fi
    done
    # Never seen, but macOS says yes and the copy before it was not seen either: the path is written in a way unknown here.
    [[ $said == 0 && -z "$was_open" ]]
  }
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

  local was_open=
  trap '' TERM INT HUP   # half-way in is the one moment not to stop

  # The copy under the old name: closed, then moved to the new name, where the step below replaces it.
  if [[ -n "$old" && -d "$old" ]]; then
    close_app "$old"
    if [[ -d "$app" ]]; then rm -rf "$old"; else mv "$old" "$app" || stop "${old:h} could not be written to." 5; fi
  fi

  # Replace the app. The old copy is kept, and put back and opened again if the new one cannot be moved in or does not open.
  # Its folder has no .app at the end: Spotlight and Login Items are to know one Dev Buddy.
  local changed_signer= kept=
  local version=$(plutil -extract CFBundleShortVersionString raw "$new/Contents/Info.plist" 2>/dev/null || print unknown)
  failed() { mkdir -p "$support" 2>/dev/null && print -r -- "$version $1" > "$support/update-failed" || true; }
  put_back() {
    close_app "$app"
    for _ in {1..50}; do   # see writable
      if [[ ! -e "$app" ]] || rm -rf "$app" 2>/dev/null; then break; fi
      sleep 0.1
    done
    [[ ! -e "$app" ]] && mv "$kept" "$app" || stop "The previous version is in $kept: move it to $app." 1
    failed "$1"
    services
    "$lsregister" -f "$app"
    opens 0 || true
  }
  if [[ -d "$app" ]]; then
    codesign --verify -R="$signer" "$app" 2>/dev/null || changed_signer=1
    close_app "$app"
    if mkdir -p "$support" 2>/dev/null && rm -rf "$previous" 2>/dev/null; then kept="$previous"; else kept="$work/old.app"; fi
    mv "$app" "$kept" || { failed folder; opens 0 || true; stop "${app:h} could not be written to. The previous version is still in place." 5; }
    rm -f "$support/update-failed"
  fi
  # Looked at again where it stands: ditto can say that all is well on a disk that ran full.
  if ! ditto "$new" "$app" || ! codesign --verify --deep --strict -R="$signer" "$app" 2>/dev/null; then
    local why=folder room=$(df -k "${app:h}" | awk 'NR==2 {print $4}')
    if (( room < $(du -sk "$new" | cut -f1) )); then why=space; fi
    [[ -z "$kept" ]] || put_back $why
    stop "${app:h} could not be written to.${kept:+ The previous version is back in place.}" 5
  fi

  # An app signed by someone else (built from source) had its own Accessibility grant, which macOS keeps showing as on
  # while it no longer works. Clearing it makes macOS ask again.
  if [[ -n "$changed_signer" ]]; then tccutil reset Accessibility "$bundle_id" >/dev/null 2>&1 || true; fi

  services

  "$lsregister" -f "$app"
  if [[ -n "$kept" ]]; then
    if ! opens 8; then
      put_back open
      stop "Version $version did not open on this Mac. The previous version is back in place." 1
    fi
  else opens 0 || stop "It is in ${app:h}, but macOS does not open it." 1; fi
  print "Done. Dev Buddy $(defaults read "$app/Contents/Info" CFBundleShortVersionString) is open in the menu bar, at the top right of the screen."
  [[ -z "$changed_signer" ]] || print "Accessibility has to be granted once more: Settings › General in Dev Buddy."
  print "To open it later: press ⌘Space and type Dev Buddy. To see what it uses or remove it: Settings › About."
}

main "$@"
