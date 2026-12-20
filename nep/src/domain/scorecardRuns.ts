import { currentLevel } from './schedule';
import { sortedEntries } from './scorecard';
import { normalizeVi, sameText } from './text';
import { diffDays } from './time';
import type {
  AppData,
  BreakPlan,
  DateKey,
  Habit,
  Id,
  ISODateTime,
  Rating,
  RatingCounts,
  RunDiff,
  RunDiffRow,
  ScorecardRun,
  ScorecardRunEntry,
} from './types';

// Kể lại ngày bình thường (SPEC §14.6 scorecardRuns). A run is a snapshot of the day as it was, so it
// may name entries that no longer exist. Awareness, never a score: the diff names each change and
// never puts a before total next to an after total.

/** R1 and Bản thân offer the re-run when there is no run, or the latest is at least this many days old. */
export const RERUN_DUE_DAYS = 28;

/** matchRuns' result: one-to-one pairs (prev, next), then the leftovers of each side. */
export interface RunMatch {
  pairs: [ScorecardRunEntry, ScorecardRunEntry][];
  gone: ScorecardRunEntry[];
  added: ScorecardRunEntry[];
}

const compareText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

/** Ascending by `at`, then id. */
export function runsInOrder(data: AppData): ScorecardRun[] {
  return Object.values(data.scorecardRuns).sort((a, b) => compareText(a.at, b.at) || compareText(a.id, b.id));
}

export function latestRun(data: AppData): ScorecardRun | undefined {
  return runsInOrder(data).at(-1);
}

/** The run just before `runId` in runsInOrder; undefined for the first one or an unknown id. */
export function previousRun(data: AppData, runId: Id): ScorecardRun | undefined {
  const runs = runsInOrder(data);
  const i = runs.findIndex((r) => r.id === runId);
  return i > 0 ? runs[i - 1] : undefined;
}

/** sortedEntries(data.entries) (non-archived, bookends included) as { id, label, rating, role? }. */
export function snapshotEntries(data: AppData): ScorecardRunEntry[] {
  return sortedEntries(data.entries).map((e) => ({
    id: e.id,
    label: e.label,
    rating: e.rating,
    ...(e.role ? { role: e.role } : {}),
  }));
}

/** The O5 counts over a snapshot (bookends counted like scorecard.ratingCounts does). */
export function runCounts(entries: readonly ScorecardRunEntry[]): RatingCounts {
  const counts: RatingCounts = { plus: 0, minus: 0, neutral: 0, unrated: 0 };
  for (const e of entries) {
    if (e.rating === '+') counts.plus++;
    else if (e.rating === '-') counts.minus++;
    else if (e.rating === '=') counts.neutral++;
    else counts.unrated++;
  }
  return counts;
}

/** Onboarding done && (no run || diffDays(today, latest.on) >= RERUN_DUE_DAYS). */
export function rerunDue(data: AppData, today: DateKey): boolean {
  if (data.progress.onboardingStep !== 'done') return false;
  const latest = latestRun(data);
  return !latest || diffDays(today, latest.on) >= RERUN_DUE_DAYS;
}

/** One-to-one, in this order: bookends by role; then by id (a rename stays the same entry); then by
 *  sameText in day order; leftovers go to gone (prev) and added (next). Pairs come in next's order. */
export function matchRuns(prev: readonly ScorecardRunEntry[], next: readonly ScorecardRunEntry[]): RunMatch {
  // next index -> prev index
  const pairOf = new Map<number, number>();
  const usedPrev = new Set<number>();
  const pair = (pi: number, ni: number) => {
    pairOf.set(ni, pi);
    usedPrev.add(pi);
  };
  const free = (pass: (p: ScorecardRunEntry, n: ScorecardRunEntry) => boolean) => {
    next.forEach((n, ni) => {
      if (pairOf.has(ni)) return;
      const pi = prev.findIndex((p, i) => !usedPrev.has(i) && pass(p, n));
      if (pi !== -1) pair(pi, ni);
    });
  };
  free((p, n) => n.role !== undefined && p.role === n.role);
  free((p, n) => p.id === n.id);
  free((p, n) => sameText(p.label, n.label));

  const pairs: [ScorecardRunEntry, ScorecardRunEntry][] = [];
  const added: ScorecardRunEntry[] = [];
  next.forEach((n, ni) => {
    const p = prev[pairOf.get(ni) ?? -1];
    if (p) pairs.push([p, n]);
    else added.push(n);
  });
  return { pairs, gone: prev.filter((_, i) => !usedPrev.has(i)), added };
}

/** 'live' when a plan on the entry existed at `at` and had not ended by then; else 'ended' when one had. */
function planAt(plans: readonly BreakPlan[], entryId: Id, at: ISODateTime): RunDiffRow['plan'] {
  const known = plans.filter((p) => p.entryId === entryId && p.createdAt <= at);
  if (known.some((p) => p.status === 'active' || (p.endedAt !== undefined && p.endedAt > at))) return 'live';
  if (known.some((p) => p.endedAt !== undefined && p.endedAt <= at)) return 'ended';
  return undefined;
}

/** The previous label of a renamed pair. Case, spacing or Unicode form alone is not a rename: such
 *  labels read the same on screen. */
const renamedFrom = (p: ScorecardRunEntry, n: ScorecardRunEntry): string | undefined =>
  normalizeVi(p.label) === normalizeVi(n.label) ? undefined : p.label;

const byCreated = <T extends { createdAt: ISODateTime; id: Id }>(a: T, b: T) =>
  compareText(a.createdAt, b.createdAt) || compareText(a.id, b.id);

/** S3. With no `prev` only `after` is filled (first: true). Habits never appear as entries. */
export function scorecardDiff(data: AppData, prev: ScorecardRun | undefined, next: ScorecardRun): RunDiff {
  const diff: RunDiff = {
    first: prev === undefined,
    changed: [],
    added: [],
    gone: [],
    unchanged: 0,
    after: runCounts(next.entries),
    habitsAdded: [],
    habitsRetired: [],
    plansStarted: [],
  };
  if (!prev) return diff;

  const plans = Object.values(data.breakPlans);
  const row = (id: Id, label: string, from: Rating | null, to: Rating | null, previousLabel?: string): RunDiffRow => {
    const plan = planAt(plans, id, next.at);
    return {
      id,
      label,
      ...(previousLabel === undefined ? {} : { previousLabel }),
      from,
      to,
      ...(plan ? { plan } : {}),
    };
  };

  const match = matchRuns(prev.entries, next.entries);
  for (const [p, n] of match.pairs) {
    if (p.rating === n.rating) diff.unchanged++;
    else diff.changed.push(row(n.id, n.label, p.rating, n.rating, renamedFrom(p, n)));
  }
  diff.added = match.added.map((n) => row(n.id, n.label, null, n.rating));
  diff.gone = match.gone.map((p) => row(p.id, p.label, p.rating, null));

  // (prev.at, next.at]: what happened between the two runs.
  const between = (at: ISODateTime | undefined): at is ISODateTime => at !== undefined && at > prev.at && at <= next.at;
  const habits = Object.values(data.habits).sort(byCreated);
  const text = (h: Habit) => ({ id: h.id, text: currentLevel(h, next.on).text });
  diff.habitsAdded = habits
    .filter((h) => between(h.createdAt) && !(h.retiredAt !== undefined && h.retiredAt <= next.at))
    .map(text);
  diff.habitsRetired = habits.filter((h) => between(h.retiredAt)).map(text);
  const snapshotLabel = new Map(next.entries.map((e) => [e.id, e.label]));
  diff.plansStarted = plans
    .filter((p) => between(p.createdAt))
    .sort(byCreated)
    .map((p) => ({ id: p.id, label: snapshotLabel.get(p.entryId) ?? data.entries[p.entryId]?.label ?? '' }));
  return diff;
}
