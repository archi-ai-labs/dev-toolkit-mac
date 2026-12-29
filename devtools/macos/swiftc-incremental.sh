#!/bin/zsh
# swiftc that compiles again only what changed, for the everyday build (build.sh). Releases and --all-tests do not use it.
#   swiftc-incremental.sh [--generated FILE]... SWIFTC-ARGS... -o OUTPUT
# A --generated file is one written anew in a temporary folder for every build: it is kept under its own name in the cache,
# and replaced only when its text changed, so it is not compiled every time.
#
# The compiled pieces stay in ~/Library/Caches/dev-buddy-build/pieces, one folder per checkout or worktree (about 90 MB each).
# A folder is emptied when the compiler, the SDK, macOS or the flags change, or when a build in it was killed half way. It is
# deleted when its checkout is gone or it was not used for 14 days. Two builds of one checkout take turns. To force a build
# from scratch: rm -r ~/Library/Caches/dev-buddy-build/pieces
set -euo pipefail
here=${0:A:h}
root=${DEVBUDDY_PIECES:-$HOME/Library/Caches/dev-buddy-build/pieces}
id=$(print -rn -- "$here" | shasum | cut -c1-12)
dir="$root/$id"
mkdir -p "$root"

typeset -a generated=() flags=() sources=()
output=
while (( $# )); do
  case "$1" in
    --generated) generated+=("$2"); shift 2 ;;
    -o) output=$2; shift 2 ;;
    *.swift) sources+=("${1:A}"); shift ;;
    *) flags+=("$1"); shift ;;
  esac
done
[[ -n "$output" ]] || { echo "swiftc-incremental.sh: -o is missing" >&2; exit 2; }

zmodload zsh/system
: >> "$root/$id.lock"
if ! zsystem flock -t 0 -f lock "$root/$id.lock" 2>/dev/null; then
  echo "Waiting for another build of this checkout..."
  zsystem flock -t 900 -f lock "$root/$id.lock" || { echo "Another build still holds $root/$id.lock" >&2; exit 1; }
fi

# Folders nobody needs any more.
for other in "$root"/*(N/); do
  [[ "$other" == "$dir" ]] && continue
  if [[ ! -d "$(cat "$other/checkout" 2>/dev/null)" || -n "$(find "$other/checkout" -mtime +14 2>/dev/null)" ]]; then rm -rf "$other" "$other.lock"; fi
done

key=$( { swiftc --version 2>&1; xcrun --show-sdk-path; xcrun --show-sdk-build-version; sw_vers -buildVersion; print -rl -- "${flags[@]}"; } | shasum | cut -c1-40)
# "unfinished" is there while the compiler runs, and stays when the build is killed: a piece may be half written.
empty() { rm -rf "$dir"; mkdir -p "$dir/generated"; print -r -- "$key" > "$dir/key"; }
[[ ! -e "$dir/unfinished" && "$(cat "$dir/key" 2>/dev/null)" == "$key" ]] || empty
mkdir -p "$dir/generated"
print -r -- "$here" > "$dir/checkout"   # its date says when the folder was last used

for file in "${generated[@]}"; do
  cmp -s "$file" "$dir/generated/${file:t}" || cp "$file" "$dir/generated/${file:t}"
  sources+=("$dir/generated/${file:t}")
done

# Where each source's pieces go (the output file map): needed both to compile in batches and to compile only what changed.
write_map() {
  local file name json
  json() { print -rn -- "\"${${1//\\/\\\\}//\"/\\\"}\"" }
  {
    print -rn -- "{\"\": {\"swift-dependencies\": $(json "$dir/module.swiftdeps")}"
    for file in "${sources[@]}"; do
      if [[ "$file" == "$here"/* ]]; then name=${${file#$here/}//\//+}
      elif [[ "$file" == "$dir"/generated/* ]]; then name=generated+${file:t}
      else name=outside+$(print -rn -- "$file" | shasum | cut -c1-12)+${file:t}; fi
      name="$dir/${name%.swift}"
      print -rn -- ", $(json "$file"): {\"object\": $(json "$name.o"), \"swiftmodule\": $(json "$name.swiftmodule"), \"swift-dependencies\": $(json "$name.swiftdeps")}"
    done
    print "}"
  } > "$dir/map.json"
}

compile() {
  write_map
  touch "$dir/unfinished"
  result=0
  # Linked at the same place every time, then copied out: with another -o the compiler starts over.
  swiftc "${flags[@]}" -enable-batch-mode -incremental -output-file-map "$dir/map.json" "${sources[@]}" -o "$dir/linked" > "$dir/last.log" 2>&1 || result=$?
  cat "$dir/last.log" >&2
  if (( result < 128 )); then rm "$dir/unfinished"; fi
}

compile
# A mistake in the code names its line. A failure that names none (the linker, the compiler itself) may come from the kept
# pieces: once more, from nothing.
if (( result )) && ! grep -qE '\.swift:[0-9]+:[0-9]+: error:' "$dir/last.log"; then
  echo "Compiling again from scratch, without the kept pieces..." >&2
  empty
  print -r -- "$here" > "$dir/checkout"
  for file in "${generated[@]}"; do cp "$file" "$dir/generated/${file:t}"; done
  compile
fi
if (( result == 0 )); then cp "$dir/linked" "$output"; fi
exit $result
