#!/bin/zsh
# Makes the trial of updating (main.swift) in DIR, which must not exist yet: "DIR/home/Dev Buddy.app" is a made-up 1.38.0 that
# finds a made-up 1.39.0. Opens nothing. Its get.sh is the real one, but for the bundle id and the project's certificate.
#   make.sh DIR [ID]
set -euo pipefail
here=${0:A:h} mac=${0:A:h:h:h}
dir=${1:?which folder?} id=${2:-local.devtools.trial.update}
[[ ! -e "$dir" ]] || { echo "$dir is already there" >&2; exit 2; }
mkdir -p "$dir"/{home,support,make,releases/good,releases/crash}; dir=${dir:A}
swiftc -O -target arm64-apple-macos26.0 -module-name UpdateTrial "$mac/Lang.swift" "$mac/Tools/ReleaseFeed.swift" "$mac/Tools/Release.swift" "$here/main.swift" -o "$dir/make/DevTools"
sed -e "s/local bundle_id=.*/local bundle_id=\"$id\"/" -e 's/ and certificate leaf = H\\"$certificate\\"//' "$mac/../../get.sh" > "$dir/make/get.sh"
if grep -q 'certificate leaf = H' "$dir/make/get.sh"; then echo "get.sh has changed: the trial cannot be made" >&2; exit 1; fi
dd if=/dev/urandom of="$dir/make/weight" bs=1m count=24 2>/dev/null   # so that the download takes a few seconds
app() {   # PATH VERSION [EXTRA PLIST]
  mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
  cp "$dir/make/DevTools" "$1/Contents/MacOS/"
  cp "$dir/make/get.sh" "$dir/make/weight" "$here/releases.py" "$mac/../index.html" "$mac/AppIcon.icns" "$1/Contents/Resources/"
  print -r -- '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>'$id'</string><key>CFBundleName</key><string>Dev Buddy (bản thử)</string><key>CFBundleExecutable</key><string>DevTools</string><key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundlePackageType</key><string>APPL</string><key>LSMinimumSystemVersion</key><string>26.0</string><key>CFBundleShortVersionString</key><string>'$2'</string><key>DevToolsBuilt</key><string>'$(date -u +%Y-%m-%dT%H:%M:%SZ)'</string><key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>'${3:-}'</dict></plist>' > "$1/Contents/Info.plist"
  codesign --force -s - "$1" 2>/dev/null
}
app "$dir/home/Dev Buddy.app" 1.38.0
for kind in good crash; do
  extra=; if [[ $kind == crash ]]; then extra='<key>TrialCrash</key><true/>'; fi
  app "$dir/make/$kind/Dev Buddy.app" 1.39.0 "$extra"
  ditto -c -k --keepParent "$dir/make/$kind/Dev Buddy.app" "$dir/releases/$kind/Dev-Buddy-1.39.0.zip"
  (cd "$dir/releases/$kind" && shasum -a 256 Dev-Buddy-1.39.0.zip > Dev-Buddy-1.39.0.zip.sha256)
done
echo "Ready: open '$dir/home/Dev Buddy.app'"
