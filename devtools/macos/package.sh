#!/bin/zsh
# Makes the prebuilt download: build/Dev-Tools-<version>.zip and its .sha256. Publishes nothing: the last lines print the
# command that does. The installed app and its services are left alone.
#
# Every release has to be signed with the same certificate: get.sh refuses any other, and macOS ties the Accessibility
# permission to it. Keep a backup (Keychain Access › login › My Certificates › Export). With a new certificate, change
# the fingerprint in get.sh, and everyone grants Accessibility once more.
set -euo pipefail
here=${0:A:h}
root=${here:h:h}
out="$root/build"
app="$out/Dev Tools.app"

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
zip="$out/Dev-Tools-$version.zip"
ditto -c -k --keepParent "$app" "$zip"
(cd "$out" && shasum -a 256 "${zip:t}" > "${zip:t}.sha256")
/bin/rm -rf "$out/Dev Tools.app"   # a second "Dev Tools" here would show up in Spotlight
echo "Ready: $zip ($(du -h "$zip" | cut -f1 | tr -d ' '))"
echo "To publish, after the version's commit is on GitHub:"
echo "  gh release create devtools--v$version '$zip' '$zip.sha256' --title 'Dev Tools $version' --notes-file NOTES.md"
