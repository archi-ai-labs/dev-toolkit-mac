#!/bin/zsh
# Installs or updates Dev Buddy (called Dev Tools until 1.18) from the prebuilt download. No Xcode needed.
#   curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
#
# Downloads the newest release, checks its checksum and that it is signed by this project's certificate, puts
# "Dev Buddy.app" in ~/Applications and opens it. Asks for no password and writes nothing else: the background
# services are switched on later, from inside the app (Settings › About lists them).
#
# The app carries a copy of this file and runs it for Settings › About › Update, with DEVTOOLS_APP set to where it is.
# Exit codes it reads: 3 network, 4 checksum or signature, 5 folder not writable, 1 anything else.
#
# The app is not notarized by Apple: the certificate check below stands in for that.
set -euo pipefail

main() {
  local repo="archi-ai-labs/dev-toolkit-mac"
  local bundle_id="local.devtools.menubar"
  local certificate="ff805519d4b36dc03a99d78cca66aba341d83b5d"   # SHA-1 of the release certificate, see package.sh
  local releases="${DEVTOOLS_RELEASES:-https://api.github.com/repos/$repo/releases?per_page=30}"   # tests point it at a file
  local app="${DEVTOOLS_APP:-$HOME/Applications/Dev Buddy.app}"
  local uid=$(id -u)
  # The app was "Dev Tools.app" until 1.18. An update started from that copy, or a fresh install next to it, moves it to
  # the new name: same bundle id and signature, so permissions and keys stay. Older downloads are still named Dev-Tools.
  local old=
  if [[ "${app:t}" == "Dev Tools.app" ]]; then old="$app"; app="${app:h}/Dev Buddy.app"
  elif [[ -d "${app:h}/Dev Tools.app" ]]; then old="${app:h}/Dev Tools.app"; fi

  stop() { print -u2 "Dev Buddy was not installed. $1"; exit ${2:-1}; }

  [[ "$(uname -m)" == arm64 ]] || stop "This Mac has an Intel chip; Apple Silicon (M1 or later) is needed."
  local macos=$(sw_vers -productVersion)
  (( ${macos%%.*} >= 26 )) || stop "macOS $macos is too old; 26 or later is needed. Update in System Settings › General › Software Update."

  work=$(mktemp -d -t dev-tools)
  trap 'rm -rf "$work"' EXIT

  # A connection that hangs gives up, so the app does not say "Updating…" for ever.
  local -a patience=(--connect-timeout 20 --speed-limit 1000 --speed-time 30)

  # The list is newest first. The repository also releases NOW (v*) and its plugin, so only devtools--v* counts.
  curl -fsSL $patience "$releases" -o "$work/releases.json" || stop "GitHub could not be reached. Check the network and try again." 3
  local url=$(grep -oE '"browser_download_url": *"[^"]*/devtools--v[^"/]*/Dev-(Buddy|Tools)-[^"/]*\.zip"' "$work/releases.json" | head -1 | cut -d'"' -f4 || true)
  [[ -n "$url" ]] || stop "There is no prebuilt download yet. To build it yourself: https://github.com/$repo#build-from-source"

  print "Downloading ${url:t}…"
  curl -fL $patience --progress-bar "$url" -o "$work/app.zip" || stop "The download stopped. Try again." 3
  curl -fsSL $patience "$url.sha256" -o "$work/app.sha256" || stop "The checksum could not be downloaded. Try again." 3
  [[ "$(shasum -a 256 "$work/app.zip" | cut -d' ' -f1)" == "$(cut -d' ' -f1 "$work/app.sha256")" ]] \
    || stop "The download is damaged (checksum differs). Try again." 4

  ditto -x -k "$work/app.zip" "$work/new"
  local new="$work/new/Dev Buddy.app"
  [[ -d "$new" ]] || new="$work/new/Dev Tools.app"
  local signer="identifier \"$bundle_id\" and certificate leaf = H\"$certificate\""
  codesign --verify --deep --strict -R="$signer" "$new" 2>/dev/null || stop "The app is not signed by this project." 4

  mkdir -p "${app:h}" 2>/dev/null || true
  [[ -w "${app:h}" && ( ! -d "$app" || -w "$app" ) ]] || stop "${app:h} cannot be written to." 5

  # The copy under the old name: closed, then moved to the new name, where the step below replaces it.
  if [[ -n "$old" && -d "$old" ]]; then
    if pkill -a -f "^$old/Contents/MacOS/DevTools\$" 2>/dev/null; then
      for _ in {1..50}; do pgrep -a -f "^$old/Contents/MacOS/DevTools\$" >/dev/null || break; sleep 0.1; done
    fi
    if [[ -d "$app" ]]; then rm -rf "$old"; else mv "$old" "$app" || stop "${old:h} could not be written to." 5; fi
  fi

  # Replace the app. The old copy is put back, and opened again, if the new one cannot be moved in.
  local changed_signer=
  if [[ -d "$app" ]]; then
    codesign --verify -R="$signer" "$app" 2>/dev/null || changed_signer=1
    # -a: when the app started this script it is an ancestor, which pkill leaves out otherwise.
    if pkill -a -f "^$app/Contents/MacOS/DevTools\$" 2>/dev/null; then
      for _ in {1..50}; do pgrep -a -f "^$app/Contents/MacOS/DevTools\$" >/dev/null || break; sleep 0.1; done
    fi
    mv "$app" "$work/old.app" || { open "$app"; stop "${app:h} could not be written to. The previous version is still in place." 5; }
  fi
  if ! ditto "$new" "$app"; then
    [[ ! -d "$work/old.app" ]] || { rm -rf "$app"; mv "$work/old.app" "$app"; open "$app"; }
    stop "${app:h} could not be written to. The previous version is back in place." 5
  fi

  # An app signed by someone else (built from source) had its own Accessibility grant, which macOS keeps showing as on
  # while it no longer works. Clearing it makes macOS ask again.
  if [[ -n "$changed_signer" ]]; then tccutil reset Accessibility "$bundle_id" >/dev/null 2>&1 || true; fi

  # Services that were running from the old copy start again on the new one. Nothing is switched on here.
  local now_job="gui/$uid/io.github.archi-ai-labs.now-dash"
  if launchctl print "$now_job" 2>/dev/null | grep -qF "$app/"; then launchctl kickstart -k "$now_job" || true; fi
  # Mac Health runs through a fixed script and needs nothing, except installs from before that script existed.
  if [[ "$(plutil -extract ProgramArguments.0 raw "$HOME/Library/LaunchAgents/local.devtools.mac-health.plist" 2>/dev/null)" == *.app/* ]]; then
    "$app/Contents/MacOS/DevTools" --health install >/dev/null || print -u2 "Mac Health readings did not restart: open Dev Buddy › Mac › Health."
  fi

  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
  open "$app"
  print "Done. Dev Buddy $(defaults read "$app/Contents/Info" CFBundleShortVersionString) is open in the menu bar, at the top right of the screen."
  [[ -z "$changed_signer" ]] || print "Accessibility has to be granted once more: Settings › General in Dev Buddy."
  print "To open it later: press ⌘Space and type Dev Buddy. To see what it uses or remove it: Settings › About."
}

main "$@"
