#!/usr/bin/env python3
"""Makes Clip/popular-sites.xz, the best-known 100,000 main domains, from the Majestic Million (majestic.com, CC BY 3.0).

  curl -r 0-16999999 -o /tmp/majestic.csv https://downloads.majestic.com/majestic_million.csv   # the first 17 of its 80 MB
  python3 Clip/make-popular.py /tmp/majestic.csv 2026-12-29                                     # the day the list was made

Run it before a release; the app never fetches the list by itself. The download is not committed. The file: a line with the day,
then the first 1,000, the next 9,000 and the rest, a blank line between them, each sorted. Sites are ranked by how many networks
link to them, so this says "well known", not "visited", and never "safe".
"""
import csv, lzma, pathlib, re, sys

here = pathlib.Path(__file__).resolve().parent
swift = (here / "NetInfo.swift").read_text()   # one set of rules for what a main domain is
usual = set(re.findall(r'"(\w+)"', re.search(r"usual: Set<String> = \[(.*?)\]", swift)[1]))
second = {k: set(re.findall(r'"(\w+)"', v)) for k, v in re.findall(r'"(\w\w)": \[(.*?)\]', re.search(r"second: \[String: Set<String>\] = \[(.*?)\n    \]", swift, re.S)[1])}


def main(host):
    part = host.split(".")
    if len(part) <= 2 or len(part[-1]) != 2:
        return ".".join(part[-2:])
    return ".".join(part[-3 if part[-2] in usual or part[-2] in second.get(part[-1], ()) else -2:])


seen = {}
with open(sys.argv[1], encoding="utf-8", errors="replace", newline="") as f:
    for row in csv.reader(f):
        if len(row) == 12 and row[0].isdigit() and re.fullmatch(r"[a-z0-9.-]{3,253}", row[2]) and "." in row[2]:
            seen.setdefault(main(row[2]), None)
        if len(seen) == 100_000:
            break
assert len(seen) == 100_000, f"only {len(seen)} names in it"
all = list(seen)
text = sys.argv[2] + "\n\n" + "\n\n".join("\n".join(sorted(g)) for g in (all[:1000], all[1000:10_000], all[10_000:])) + "\n"
data = lzma.compress(text.encode(), preset=9 | lzma.PRESET_EXTREME)
(here / "popular-sites.xz").write_bytes(data)
print(len(text), "bytes,", len(data), "packed")
