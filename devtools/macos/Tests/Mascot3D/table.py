"""table.py FILE : middle value (lowest to highest) of every case that `run.sh round` measured.
d... is a reading of the whole Mac or of WindowServer minus the same reading right before the window appeared."""
import collections, json, statistics, sys

rows = collections.defaultdict(list)
for line in open(sys.argv[1]):
    kind, state, rate, now, before = line.split()
    now, before = json.loads(now), json.loads(before)
    # Left out: the Mac was busy with something else, right before or during the run.
    if max(now["macCPU"], before["macCPU"]) >= 30 or max(now["othersGPU"], before["othersGPU"]) >= 3:
        continue
    rows[kind, state].append({"rate": float(rate), **now, **{"d" + k: now[k] - before[k] for k in before}})
keys = {"rate": 1, "footprint": 1, "cpu": 2, "gpu": 2, "dserverCPU": 1, "dserverGPU": 1, "dgpuBusy": 1, "dgpuW": 3, "gpuMHz": 0, "macCPU": 0}
print("case".ljust(17), *(k.rjust(20) for k in keys))
for k in sorted(rows):
    v = rows[k]
    def cell(n, d):
        x = [r[n] for r in v]
        return f"{statistics.median(x):.{d}f} ({min(x):.{d}f}..{max(x):.{d}f})"
    print(" ".join(k).ljust(17), *(cell(*n).rjust(20) for n in keys.items()), len(v))
