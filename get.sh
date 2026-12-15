#!/bin/zsh
# Installs or updates Dev Tools from the prebuilt download. No Xcode needed.
#   curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
#
# Downloads the newest release, checks its checksum and that it is signed by this project's certificate, puts
# "Dev Tools.app" in ~/Applications and opens it. Asks for no password and writes nothing else: the background
# services are switched on later, from inside the app (Settings › About lists them).
#
# The app is not notarized by Apple: the certificate check below stands in for that.
set -euo pipefail

main() {
  local repo="archi-ai-labs/dev-toolkit-mac"
  local bundle_id="local.devtools.menubar"
  local certificate="82f422b1ee233438f2c83dc6f6a52f987a65b637"   # SHA-1 of the release certificate, see package.sh
  local releases="${DEVTOOLS_RELEASES:-https://api.github.com/repos/$repo/releases?per_page=30}"   # tests point it at a file
  local app="$HOME/Applications/Dev Tools.app"
  local uid=$(id -u)

  stop() { print -u2 "Dev Tools was not installed. $1"; exit 1; }

  [[ "$(uname -m)" == arm64 ]] || stop "This Mac has an Intel chip; Apple Silicon (M1 or later) is needed."
  local macos=$(sw_vers -productVersion)
  (( ${macos%%.*} >= 26 )) || stop "macOS $macos is too old; 26 or later is needed. Update in System Settings › General › Software Update."

  work=$(mktemp -d -t dev-tools)
  trap 'rm -rf "$work"' EXIT

  # The list is newest first. The repository also releases NOW (v*) and its plugin, so only devtools--v* counts.
  curl -fsSL "$releases" -o "$work/releases.json" || stop "GitHub could not be reached. Check the network and try again."
  local url=$(grep -oE '"browser_download_url": *"[^"]*/devtools--v[^"/]*/Dev-Tools-[^"/]*\.zip"' "$work/releases.json" | head -1 | cut -d'"' -f4 || true)
  [[ -n "$url" ]] || stop "There is no prebuilt download yet. To build it yourself: https://github.com/$repo#build-from-source"

  print "Downloading ${url:t}…"
  curl -fL --progress-bar "$url" -o "$work/app.zip" || stop "The download stopped. Try again."
  curl -fsSL "$url.sha256" -o "$work/app.sha256" || stop "The checksum could not be downloaded. Try again."
  [[ "$(shasum -a 256 "$work/app.zip" | cut -d' ' -f1)" == "$(cut -d' ' -f1 "$work/app.sha256")" ]] \
    || stop "The download is damaged (checksum differs). Try again."

  ditto -x -k "$work/app.zip" "$work/new"
  local new="$work/new/Dev Tools.app"
  local signer="identifier \"$bundle_id\" and certificate leaf = H\"$certificate\""
  codesign --verify --deep --strict -R="$signer" "$new" 2>/dev/null || stop "The app is not signed by this project."

  # Replace the app. The old copy is put back if the new one cannot be moved in.
  local changed_signer=
  if [[ -d "$app" ]]; then
    codesign --verify -R="$signer" "$app" 2>/dev/null || changed_signer=1
    if pkill -f "^$app/Contents/MacOS/DevTools\$" 2>/dev/null; then sleep 1; fi
    mv "$app" "$work/old.app"
  fi
  mkdir -p "$HOME/Applications"
  if ! ditto "$new" "$app"; then
    [[ ! -d "$work/old.app" ]] || { rm -rf "$app"; mv "$work/old.app" "$app"; }
    stop "~/Applications could not be written to. The previous version is back in place."
  fi

  # An app signed by someone else (built from source) had its own Accessibility grant, which macOS keeps showing as on
  # while it no longer works. Clearing it makes macOS ask again.
  if [[ -n "$changed_signer" ]]; then tccutil reset Accessibility "$bundle_id" >/dev/null 2>&1 || true; fi

  # Services that were running from the old copy start again on the new one. Nothing is switched on here.
  local now_job="gui/$uid/io.github.archi-ai-labs.now-dash"
  if launchctl print "$now_job" 2>/dev/null | grep -qF "$app/"; then launchctl kickstart -k "$now_job" || true; fi
  # Mac Health runs through a fixed script and needs nothing, except installs from before that script existed.
  if [[ "$(plutil -extract ProgramArguments.0 raw "$HOME/Library/LaunchAgents/local.devtools.mac-health.plist" 2>/dev/null)" == *.app/* ]]; then
    "$app/Contents/MacOS/DevTools" --health install >/dev/null || print -u2 "Mac Health readings did not restart: open Dev Tools › Mac › Health."
  fi

  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
  open "$app"
  print "Done. Dev Tools $(defaults read "$app/Contents/Info" CFBundleShortVersionString) is open in the menu bar, at the top right of the screen."
  [[ -z "$changed_signer" ]] || print "Accessibility has to be granted once more: Settings › General in Dev Tools."
  print "To open it later: press ⌘Space and type Dev Tools. To see what it uses or remove it: Settings › About."
}

main "$@"
