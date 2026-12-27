#!/bin/zsh
# Tests, then builds "Dev Buddy Pointer Trial.app" into DIR. Installs nothing and never touches Dev Buddy.
#   build-trial.sh DIR
set -euo pipefail
mac=${0:A:h:h:h}
out=${1:?which folder?}; out=${out:A}
app="$out/Dev Buddy Pointer Trial.app"
target=arm64-apple-macos26.0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# The number build.sh would give this commit, with the word trial.
base=$(sed -n 's/^version=//p' "$mac/build.sh")
version=${base%.*}.$(( ${base##*.} + $(git -C "$mac" rev-list --count "devtools--v$base..HEAD") ))
commit=$(git -C "$mac" rev-parse --short=7 HEAD)
if [[ -n "$(git -C "$mac" status --porcelain -- Pointer Tests/Pointer Buddy/BuddyPen.swift)" ]]; then commit+=+; fi

core=("$mac/Buddy/BuddyPen.swift" "$mac"/Pointer/{PointerImage,PointerServer,PointerKeeper,PointerArt,Creature,CreatureRobot,CreatureArt}.swift)
live=("$mac"/Pointer/{PointerWatch,VolumeWatch,CreatureVoice,CreaturePainter,CreatureStage}.swift)
swiftc -O -target $target -o "$tmp/tests" "${core[@]}" "$mac/Tests/Pointer/main.swift" & tests=$!
swiftc -O -target $target -o "$tmp/PointerGuard" "${core[@]}" "$mac/Pointer/Guard/main.swift" & guard=$!
swiftc -O -target $target -o "$tmp/PointerTrial" "${core[@]}" "${live[@]}" "$mac/Pointer/Trial/main.swift" & trial=$!
wait $tests; wait $guard; wait $trial
"$tmp/tests"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$mac/Pointer/Creature.metal" "$app/Contents/Resources/"
cp "$tmp/PointerGuard" "$tmp/PointerTrial" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.devtools.pointer-trial</string>
<key>CFBundleName</key><string>Dev Buddy Pointer Trial</string>
<key>CFBundleExecutable</key><string>PointerTrial</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>TrialVersion</key><string>$version-trial ($commit)</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSMultipleInstancesProhibited</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force -s - "$app/Contents/MacOS/PointerGuard"
codesign --force -s - "$app"
echo "$app  $version-trial ($commit)"
