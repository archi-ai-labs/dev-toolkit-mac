import { dayRel } from './time';
import type { Id, Minute, RatingCounts, ScorecardEntry } from './types';

// The typical-day template ("Habits Scorecard"). SPEC §8.3, architecture §7.1.
// `order` is the only source of sequence. The wake bookend is always first and the sleep
// bookend always last; no operation here may move an entry before wake or after sleep.
// Functions return new records and leave their input untouched; updatedAt is the caller's job.

export type Entries = Record<Id, ScorecardEntry>;

export const WAKE_ORDER = 1000;
export const SLEEP_ORDER = 1_000_000;

const ORDER_STEP = 1000;

/** Non-archived entries ascending by order. */
export function sortedEntries(entries: Entries): ScorecardEntry[] {
  return Object.values(entries)
    .filter((e) => !e.archivedAt)
    .sort((a, b) => a.order - b.order || compareText(a.createdAt, b.createdAt) || compareText(a.id, b.id));
}

const compareText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

export function wakeEntry(entries: Entries): ScorecardEntry | undefined {
  return sortedEntries(entries).find((e) => e.role === 'wake');
}

export function sleepEntry(entries: Entries): ScorecardEntry | undefined {
  return sortedEntries(entries).find((e) => e.role === 'sleep');
}

/** Midpoint of a and b; a undefined -> b − 1000; b undefined -> a + 1000. */
export function orderBetween(a: number | undefined, b: number | undefined): number {
  if (a === undefined) return b === undefined ? WAKE_ORDER : b - ORDER_STEP;
  if (b === undefined) return a + ORDER_STEP;
  return (a + b) / 2;
}

/** Writes order = 1000 * (i + 1) along `seq`, copying only entries whose order changes. */
function withSequence(entries: Entries, seq: readonly ScorecardEntry[]): Entries {
  const out: Entries = { ...entries };
  seq.forEach((e, i) => {
    const order = ORDER_STEP * (i + 1);
    if (e.order !== order) out[e.id] = { ...e, order };
  });
  return out;
}

/** Reassign order = 1000 * (i + 1) to non-archived entries in current sequence (archived keep theirs). */
export function rebalance(entries: Entries): Entries {
  return withSequence(entries, sortedEntries(entries));
}

/** Order for a slot between two neighbours, or undefined when the gap is too small (< 1 either side). */
function slotOrder(prev: ScorecardEntry | undefined, next: ScorecardEntry | undefined): number | undefined {
  if (prev && next && next.order - prev.order < 2) return undefined;
  return orderBetween(prev?.order, next?.order);
}

/** Order value for a new entry right after `afterId` (default: after the last non-sleep entry),
 *  always before the sleep bookend. Rebalances first when the gap would drop below 1. */
export function insertAfter(entries: Entries, afterId?: Id): { order: number; entries: Entries } {
  const place = (es: Entries): { order: number | undefined; entries: Entries } => {
    const seq = sortedEntries(es);
    const sleepIdx = seq.findIndex((e) => e.role === 'sleep');
    const lastBeforeSleep = (sleepIdx === -1 ? seq.length : sleepIdx) - 1;
    const found = afterId === undefined ? -1 : seq.findIndex((e) => e.id === afterId);
    // Unknown id, no id, or the sleep bookend (or beyond): insert after the last non-sleep entry.
    const idx = found === -1 || (sleepIdx !== -1 && found >= sleepIdx) ? lastBeforeSleep : found;
    return { order: slotOrder(seq[idx], seq[idx + 1]), entries: es };
  };

  const first = place(entries);
  if (first.order !== undefined) return { order: first.order, entries };
  const balanced = place(rebalance(entries));
  return { order: balanced.order ?? orderBetween(undefined, undefined), entries: balanced.entries };
}

const isTimed = (e: ScorecardEntry): e is ScorecardEntry & { timeMin: Minute } => e.timeMin !== undefined;

/** Whether a slot in `rest` (between rest[s-1] and rest[s]) agrees with time `t`. Bookends are not
 *  compared: nothing can be placed before wake or after sleep anyway. */
function slotFits(rest: readonly ScorecardEntry[], s: number, t: number, dayStartMin: Minute): boolean {
  const above = rest.slice(0, s).reverse().find((e) => isTimed(e) && e.role !== 'wake');
  const below = rest.slice(s).find((e) => isTimed(e) && e.role !== 'sleep');
  return (
    (above?.timeMin === undefined || dayRel(above.timeMin, dayStartMin) <= t) &&
    (below?.timeMin === undefined || dayRel(below.timeMin, dayStartMin) >= t)
  );
}

/** Move the timed entry `id` between its timed neighbours by dayRel. Untimed entries keep
 *  their relative order. Bookends never move. Returns updated entries.
 *  The entry moves as little as possible: to the nearest slot whose timed neighbours agree with
 *  its time. When leftover inversions leave no such slot, it goes before the first later entry. */
export function placeByTime(entries: Entries, id: Id, dayStartMin: Minute): Entries {
  const target = entries[id];
  if (!target || target.archivedAt || target.role || target.timeMin === undefined) return entries;
  const t = dayRel(target.timeMin, dayStartMin);

  const seq = sortedEntries(entries);
  const current = seq.findIndex((e) => e.id === id);
  const rest = seq.filter((e) => e.id !== id);
  const wakeIdx = rest.findIndex((e) => e.role === 'wake');
  const sleepIdx = rest.findIndex((e) => e.role === 'sleep');
  const lo = wakeIdx + 1;
  const hi = sleepIdx === -1 ? rest.length : sleepIdx;

  if (current >= lo && current <= hi && slotFits(rest, current, t, dayStartMin)) return entries;

  let slot: number | undefined;
  for (let d = 0; d <= rest.length && slot === undefined; d++) {
    for (const s of [current - d, current + d]) {
      if (s >= lo && s <= hi && slotFits(rest, s, t, dayStartMin)) {
        slot = s;
        break;
      }
    }
  }
  if (slot === undefined) {
    const later = rest.findIndex((e, i) => i >= lo && i < hi && isTimed(e) && dayRel(e.timeMin, dayStartMin) > t);
    slot = later === -1 ? hi : later;
  }

  const order = slotOrder(rest[slot - 1], rest[slot]);
  if (order !== undefined) return { ...entries, [id]: { ...target, order } };
  return withSequence(entries, [...rest.slice(0, slot), target, ...rest.slice(slot)]);
}

/** The nearest timed entry above `id`, when its dayRel is greater than id's; else null.
 *  Only the nearest one is compared, so a "Chuyển" (placeByTime) always has something to fix.
 *  Bookends are never reported: the wake entry cannot be passed and bookends do not move. */
export function outOfOrder(entries: Entries, id: Id, dayStartMin: Minute): { above: Id } | null {
  const target = entries[id];
  if (!target || target.archivedAt || target.role || target.timeMin === undefined) return null;
  const seq = sortedEntries(entries);
  const idx = seq.findIndex((e) => e.id === id);
  const above = seq
    .slice(0, idx)
    .reverse()
    .find((e) => isTimed(e) && e.role !== 'wake');
  if (above?.timeMin === undefined) return null;
  return dayRel(above.timeMin, dayStartMin) > dayRel(target.timeMin, dayStartMin) ? { above: above.id } : null;
}

/** The wake bookend, when the timed entry `id` comes earlier in the day than it ("05:45 Tắt báo thức"
 *  against "06:30 Thức dậy"); else null. No order operation can move an entry above the wake bookend,
 *  so outOfOrder never reports this case: the fix is to move the wake time instead. Check this first. */
export function beforeWake(entries: Entries, id: Id, dayStartMin: Minute): { wakeId: Id; wakeMin: Minute } | null {
  const target = entries[id];
  if (!target || target.archivedAt || target.role || target.timeMin === undefined) return null;
  const wake = wakeEntry(entries);
  if (wake?.timeMin === undefined) return null;
  return dayRel(target.timeMin, dayStartMin) < dayRel(wake.timeMin, dayStartMin)
    ? { wakeId: wake.id, wakeMin: wake.timeMin }
    : null;
}

/** The sleep bookend, when the timed entry `id` comes later in the day than it ("23:30 Tắt đèn" against
 *  "23:00 Đi ngủ"); else null. The mirror of beforeWake, checked after it and before outOfOrder. Needs
 *  both bookend times, and a sleep time after the wake time within the logical day: a night shift that
 *  sleeps before it wakes (by dayRel) has no "too late" to report. */
export function afterSleep(entries: Entries, id: Id, dayStartMin: Minute): { sleepId: Id; sleepMin: Minute } | null {
  const target = entries[id];
  if (!target || target.archivedAt || target.role || target.timeMin === undefined) return null;
  const wake = wakeEntry(entries);
  const sleep = sleepEntry(entries);
  if (wake?.timeMin === undefined || sleep?.timeMin === undefined) return null;
  const sleepRel = dayRel(sleep.timeMin, dayStartMin);
  if (sleepRel <= dayRel(wake.timeMin, dayStartMin)) return null;
  return dayRel(target.timeMin, dayStartMin) > sleepRel ? { sleepId: sleep.id, sleepMin: sleep.timeMin } : null;
}

/** Ids of timed entries whose dayRel is lower than an earlier timed entry's. */
export function timeInversions(entries: Entries, dayStartMin: Minute): Id[] {
  const out: Id[] = [];
  let max = -1;
  for (const e of sortedEntries(entries)) {
    if (e.timeMin === undefined) continue;
    const r = dayRel(e.timeMin, dayStartMin);
    if (r < max) out.push(e.id);
    else max = r;
  }
  return out;
}

/** Counts over non-archived entries, bookends included. */
export function ratingCounts(entries: Entries): RatingCounts {
  const counts: RatingCounts = { plus: 0, minus: 0, neutral: 0, unrated: 0 };
  for (const e of sortedEntries(entries)) {
    if (e.rating === '+') counts.plus++;
    else if (e.rating === '-') counts.minus++;
    else if (e.rating === '=') counts.neutral++;
    else counts.unrated++;
  }
  return counts;
}

/** Vertical gap in px between two timed rows: min(40, round(4 * sqrt(max(0, deltaMin)))). */
export function gapPx(deltaMin: number): number {
  return Math.min(40, Math.round(4 * Math.sqrt(Math.max(0, deltaMin))));
}
