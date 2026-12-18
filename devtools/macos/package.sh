#!/bin/zsh
# Makes the prebuilt download: build/Dev-Buddy-<version>.zip and its .sha256. Publishes nothing: the last lines print the
# command that does. The installed app and its services are left alone.
#
# Every release has to be signed with the same certificate: get.sh refuses any other, and macOS ties the Accessibility
# permission to it. Keep a backup (Keychain Access › login › My Certificates › Export). With a new certificate, change
# the fingerprint in get.sh, and everyone grants Accessibility once more.
set -euo pipefail
here=${0:A:h}
root=${here:h:h}
out="$root/build"
app="$out/Dev Buddy.app"

mkdir -p "$out"
"$here/build.sh" --package "$out"

pinned=$(sed -nE 's/^ *local certificate="([0-9a-f]{40})".*/\1/p' "$root/get.sh")
codesign --verify --deep --strict -R="identifier \"local.devtools.menubar\" and certificate leaf = H\"$pinned\"" "$app" \
  || { echo "Signed with another certificate than the one in get.sh ($pinned): the installer would refuse this build." >&2; exit 1; }
# Nothing of the Mac it was built on may be inside: such a path works here and nowhere else.
if grep -rqF "$HOME" "$app"; then
  echo "The app contains a path from this Mac:" >&2
  grep -rlF "$HOME" "$app" >&2
  exit 1
fi

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
zip="$out/Dev-Buddy-$version.zip"
ditto -c -k --keepParent "$app" "$zip"
(cd "$out" && shasum -a 256 "${zip:t}" > "${zip:t}.sha256")
# Apps from before the rename (1.17 and older) update with their own copy of get.sh, which looks only for Dev-Tools-*.zip
# holding "Dev Tools.app". The same signed app under that folder name: the signature does not cover the folder's name.
# The next update, made with the new get.sh, moves it to "Dev Buddy.app".
old_zip="$out/Dev-Tools-$version.zip"
/bin/rm -rf "$out/old" && mkdir -p "$out/old" && ditto "$app" "$out/old/Dev Tools.app"
ditto -c -k --keepParent "$out/old/Dev Tools.app" "$old_zip"
(cd "$out" && shasum -a 256 "${old_zip:t}" > "${old_zip:t}.sha256")
/bin/rm -rf "$out/Dev Buddy.app" "$out/old"   # a second copy here would show up in Spotlight
echo "Ready: $zip ($(du -h "$zip" | cut -f1 | tr -d ' ')), and $old_zip for updates from 1.17 and older"
echo "To publish, after the version's commit is on GitHub:"
echo "  gh release create devtools--v$version '$zip' '$zip.sha256' '$old_zip' '$old_zip.sha256' --title 'Dev Buddy $version' --notes-file NOTES.md"
