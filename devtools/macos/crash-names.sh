#!/bin/zsh
# Reads a crash report of Dev Buddy with the names of its functions, which build.sh keeps packed inside the app.
#   crash-names.sh REPORT.ips [APP]     APP: the copy that crashed, or one of the same build (default: ~/Applications/Dev Buddy.app)
# Reports are in ~/Library/Logs/DiagnosticReports. Changes nothing.
set -euo pipefail
report=${1:?which report (.ips)?}
app=${2:-$HOME/Applications/Dev Buddy.app}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/names"
aa extract -i "$app/Contents/Resources/DevTools.dSYM.aar" -d "$tmp/names"
names="$tmp/names/Contents/Resources/DWARF/DevTools"
/usr/bin/python3 - "$report" "$names" "$(dwarfdump --uuid "$names")" <<'PY'
import json, subprocess, sys
report, names, uuids = sys.argv[1:]
body = json.loads(open(report).read().split("\n", 1)[1])   # the first line is a summary of its own
images = body["usedImages"]
own = next((i for i, m in enumerate(images) if m.get("name") == "DevTools"), None)
if own is None: sys.exit("Not a report of Dev Buddy: DevTools is not in it")
if images[own]["uuid"].upper() not in uuids.upper(): sys.exit("The report is from another build than this app")
base, arch = images[own]["base"], images[own].get("arch", "arm64")
for n, thread in enumerate(body["threads"]):
    frames = thread["frames"]
    asked = [hex(base + f["imageOffset"]) for f in frames if f["imageIndex"] == own]
    found = iter(subprocess.run(["atos", "-o", names, "-arch", arch, "-l", hex(base), *asked],
                                capture_output=True, text=True, check=True).stdout.splitlines() if asked else [])
    print(f"\nThread {n}" + (" (crashed)" if thread.get("triggered") else "") + (f": {thread['queue']}" if thread.get("queue") else ""))
    for k, f in enumerate(frames):
        name = next(found) if f["imageIndex"] == own else f"{f.get('symbol', hex(f['imageOffset']))} (in {images[f['imageIndex']].get('name', '?')})"
        print(f"  {k:3} {name}")
PY
