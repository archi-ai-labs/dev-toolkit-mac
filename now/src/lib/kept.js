import fs from 'node:fs/promises';
import path from 'node:path';

/**
 * Answers from git, kept while nobody looks at the dashboard.
 *
 * Every scan asks git about every repository, and the child processes were more than half of what a scan costs
 * (24/12/2026: 0.29 of 0.49 s of processor time). With no page open the scan only feeds the menu bar, which shows the
 * quota and the waiting sessions and nothing from git, so an answer a few minutes old will do there. A page that is open
 * always gets fresh ones (`maxAge` 0).
 *
 * A commit, checkout, reset or `git add` moves the files in `stampOf`, and then the kept answer is not used, whatever its
 * age. An edited file moves none of them: that is what `KEEP_MS` is for.
 */
export const KEEP_MS = 5 * 60_000;

const kept = new Map();

/** Times of the files git rewrites. A linked worktree has a `.git` file instead: no stamp, age alone decides. */
async function stampOf(dir) {
  const times = await Promise.all(
    ['HEAD', 'index', 'logs/HEAD'].map((f) => fs.stat(path.join(dir, '.git', f)).then((s) => s.mtimeMs, () => 0)),
  );
  return times.join(' ');
}

/**
 * `read()` or its kept answer. `usable` says whether an answer may be kept: one that failed must be asked again.
 * The answer is copied both ways, because the state built from it is changed afterwards.
 */
export async function keptAnswer(dir, what, maxAge, read, usable = () => true, now = Date.now) {
  const key = `${what}\0${dir}`;
  const stamp = await stampOf(dir); // before reading: a change made meanwhile then counts as new
  const old = kept.get(key);
  if (old && maxAge > 0 && old.stamp === stamp && now() - old.at < maxAge) return structuredClone(old.value);
  const value = await read();
  if (usable(value)) kept.set(key, { at: now(), stamp, value: structuredClone(value) });
  else kept.delete(key);
  return value;
}

/** Forgets the repositories that are gone. */
export function forgetExcept(dirs) {
  const here = new Set(dirs);
  for (const key of kept.keys()) if (!here.has(key.slice(key.indexOf('\0') + 1))) kept.delete(key);
}
