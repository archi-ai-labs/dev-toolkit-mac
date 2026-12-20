#!/bin/zsh
# Installs or updates Dev Buddy in one go: checks this Mac, then builds and opens the app.
# Anything missing is listed at once, each with what to do. Nothing is installed until every check passes.
set -euo pipefail
root=${0:A:h}
typeset -a todo

[[ "$(uname -m)" == arm64 ]] || todo+=("This Mac has an Intel chip. Dev Buddy needs Apple Silicon (M1 or later).")
macos=$(sw_vers -productVersion)
(( ${macos%%.*} >= 26 )) || todo+=("macOS $macos is too old, 26 or later is needed. Update in System Settings › General › Software Update.")

if ! xcodebuild -version >/dev/null 2>&1; then
  if [[ -d /Applications/Xcode.app ]]; then
    todo+=("Xcode is installed but not ready. Run:  sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept && xcodebuild -runFirstLaunch")
  else
    todo+=("Xcode is missing (the Command Line Tools alone are not enough). Install it from the App Store, then open it once.")
  fi
fi

# The same places now/bin/now-dash-service looks in: nvm first, then PATH.
nvm_nodes=("${NVM_DIR:-$HOME/.nvm}"/versions/node/*/bin/node(Nn))   # n: v9 sorts before v24
node_bin=${nvm_nodes[-1]:-}
[[ -n "$node_bin" ]] || node_bin=$(PATH="/opt/homebrew/bin:/usr/local/bin:$PATH" whence -p node || true)
if [[ -z "$node_bin" ]]; then
  todo+=("Node.js is missing. Install it from https://nodejs.org, or run:  brew install node")
elif ! "$node_bin" -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 18 || (a === 18 && b >= 10) ? 0 : 1)'; then
  todo+=("Node.js $("$node_bin" -v) is too old, 18.10 or later is needed. Install a newer one from https://nodejs.org")
fi

# The NOW server's Rust part (now/server) is built with cargo. rustup puts it in ~/.cargo/bin.
whence -p cargo >/dev/null || [[ -x "$HOME/.cargo/bin/cargo" ]] \
  || todo+=("Rust is missing (for the NOW server). Install it from https://rustup.rs")

if (( ${#todo} )); then
  print -u2 "Not ready yet. Fix these, then run ./install.sh again:"
  for t in $todo; do print -u2 "  • $t"; done
  exit 1
fi

# npm (called by now/bin/install-service) sits next to node.
export PATH="${node_bin:h}:$PATH"

# A fixed local certificate keeps the Accessibility permission across updates. Without it the app still works.
"$root/devtools/macos/make-cert.sh" || print -u2 "No signing certificate: macOS will ask for Accessibility again after each update."

log=$(mktemp -t devtools-install)
print "Building Dev Buddy. This takes a few minutes…"
if ! "$root/devtools/macos/build.sh" >"$log" 2>&1; then
  tail -30 "$log" >&2
  print -u2 "\nThe build stopped. Full log: $log"
  exit 1
fi
rm -f "$log"
print "Done. Dev Buddy is open in the menu bar, at the top right of the screen."
print "To open it later: press ⌘Space and type Dev Buddy, or press ⌃⌥T while it is running."
