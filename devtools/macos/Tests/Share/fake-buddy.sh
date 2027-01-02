#!/bin/zsh
# A second buddy in the Terminal, to try file sharing with Dev Buddy on one Mac. Same wire code as the app;
# its own key and port in $TMPDIR/devbuddy-fake, never the keychain.
#   fake-buddy.sh            lists the commands
set -euo pipefail
here=${0:A:h}; src=${here:h:h}
bin="${TMPDIR:-/tmp}/devbuddy-fake/fake-buddy"
mkdir -p "${bin:h}"
files=("$src/Lang.swift" "$src"/Buddy/ShareWire.swift "$src"/Buddy/ShareTalk.swift "$src"/Buddy/ShareCall.swift "$src"/Buddy/ShareChat.swift "$src"/Buddy/ShareNet.swift \
       "$src"/Clip/KeychainTrust.swift "$src"/Clip/PublicVault.swift "$src"/Clip/VaultName.swift "$src"/Tools/SupportFolder.swift "$src"/Sync/SyncCore.swift "$src"/Sync/SyncWire.swift "$here/FakeBuddy.swift")
main="${bin:h}/main.swift"   # top-level code must sit in a file called main.swift
# Built again only when a source changed.
if [[ ! -x "$bin" ]] || [[ -n "$(find "${files[@]}" -newer "$bin" 2>/dev/null)" ]]; then
  print -u2 "Building the fake buddy…"
  cp "$here/FakeBuddy.swift" "$main"
  swiftc -O -target arm64-apple-macos26.0 -o "$bin" "${files[@]:0:12}" "$main" 2>&1 | grep -E "error:" >&2 || true
  [[ -x "$bin" ]] || exit 1
fi
exec "$bin" "$@"
