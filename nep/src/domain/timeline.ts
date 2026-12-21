import { anchorEnds, anchorKindOf, anchorLabel, dayStacks, issuesFor, type DayStack } from './anchors';
import { livePlansByEntry, planRow } from './breakPlan';
import { habitStatsFor } from './rhythm';
import { entryScheduledOn, isScheduled } from './schedule';
import { gapPx, sleepEntry, wakeEntry } from './scorecard';
import { dayRel, diffDays } from './time';
import type { AnchorRef, AppData, BreakPlan, DateKey, Habit, HabitStats, Id, Minute, TimelineItem } from './types';

// The 24h day view. SPEC §8.8 rules 1–9, plus break-plan rows (SPEC §13.5).

/** Gaps longer than this are drawn compressed with a label instead of as vertical space. */
const COMPRESS_GAP_MIN = 120;
const MIN_RUN = 4;
const NEW_DAYS = 7;

type HabitItem = Extract<TimelineItem, { kind: 'habit' }>;

/** Rule 3: known dayRel positions, with unknown ones interpolated linearly by index between the
 *  nearest known neighbours. Entries outside the known range stay undefined. Never displayed. */
function positions(known: readonly (number | undefined)[]): (number | undefined)[] {
  const out = [...known];
  let prev = -1;
  for (let i = 0; i < known.length; i++) {
    const v = known[i];
    if (v === undefined) continue;
    const pv = known[prev];
    if (prev >= 0 && pv !== undefined && i - prev > 1) {
      for (let j = prev + 1; j < i; j++) out[j] = pv + ((v - pv) * (j - prev)) / (i - prev);
    }
    prev = i;
  }
  return out;
}

/** Rule 4: index of the entry the now marker goes in front of, or undefined when now is not
 *  bracketed by a known time at or before it and a known time after it. */
function nowIndex(known: readonly (number | undefined)[], nowRel: number): number | undefined {
  const pos = positions(known);
  const i = pos.findIndex((p) => p !== undefined && p > nowRel);
  if (i <= 0) return undefined;
  const knownBefore = known.slice(0, i).some((k) => k !== undefined && k <= nowRel);
  const knownAfter = known.slice(i).some((k) => k !== undefined && k > nowRel);
  return knownBefore && knownAfter ? i : undefined;
}

/** Rule 5: maximal runs of at least MIN_RUN quiet entries, as [start, end) index pairs. An entry with a
 *  live break plan counts like one that anchors a habit (SPEC §13.5): it and its direct neighbours
 *  always stay visible. */
function quietRuns(
  stacks: readonly DayStack[],
  hasPrep: readonly boolean[],
  hasPlan: readonly boolean[],
  now: number | undefined,
): [number, number][] {
  const pinned = stacks.map((s, i) => s.habits.length > 0 || !!hasPlan[i]);
  const quiet = stacks.map(
    (s, i) =>
      !s.entry.role &&
      !pinned[i] &&
      !pinned[i - 1] &&
      !pinned[i + 1] &&
      !hasPrep[i] &&
      i !== now &&
      (now === undefined || i !== now - 1),
  );
  const runs: [number, number][] = [];
  for (let i = 0; i < quiet.length; ) {
    if (!quiet[i]) {
      i++;
      continue;
    }
    let j = i;
    while (quiet[j]) j++;
    if (j - i >= MIN_RUN) runs.push([i, j]);
    i = j;
  }
  return runs;
}

/** Prep lines (laws.easy with attachToEntryId) of active habits due today, keyed by entry, in day
 *  order. A habit that is not due today (off its schedule, before its start date, paused) asks for
 *  no preparation. */
function prepLinesByEntry(
  stacks: readonly DayStack[],
  orphans: readonly Habit[],
  today: DateKey,
): Map<Id, { habitId: Id; text: string }[]> {
  const out = new Map<Id, { habitId: Id; text: string }[]>();
  for (const h of [...stacks.flatMap((s) => s.habits), ...orphans]) {
    const easy = h.laws.easy;
    if (h.lifecycle !== 'active' || !isScheduled(h, today) || !easy?.attachToEntryId || !easy.prep.trim()) continue;
    const line = { habitId: h.id, text: easy.prep };
    const lines = out.get(easy.attachToEntryId);
    if (lines) lines.push(line);
    else out.set(easy.attachToEntryId, [line]);
  }
  return out;
}

/** `endOf` is one anchorEnds(data) for the whole day, so each chain is walked once, not once per row;
 *  `statsOf` is one habitStatsFor(data, today), so the check-ins are read once, not once per row. */
function habitItem(
  data: AppData,
  h: Habit,
  today: DateKey,
  endOf: (ref: AnchorRef) => Minute | undefined,
  statsOf: (h: Habit) => HabitStats,
): HabitItem {
  const stats = statsOf(h);
  const timeMin = h.timeMin ?? endOf(h.anchor);
  const attractive = h.laws.attractive;
  return {
    kind: 'habit',
    habit: h,
    anchorLabel: anchorLabel(data, h.anchor, today),
    anchorKind: anchorKindOf(data, h.anchor),
    chained: h.anchor.type === 'habit',
    ...(timeMin === undefined ? {} : { timeMin }),
    stats,
    isNew: diffDays(today, h.startDate) < NEW_DAYS,
    ...(attractive?.kind === 'bundle'
      ? { bundle: { text: attractive.wanted, unlocked: stats.today === 'done' } }
      : {}),
    issues: issuesFor(data, h, today),
  };
}

/** `opts.stats`, when given, must be habitStatsFor(data, today): a caller that rebuilds the day every
 *  minute keeps one per (data, today), so the minute tick does not work the stats out again. */
export function buildTimeline(
  data: AppData,
  today: DateKey,
  nowMin: Minute,
  opts: { expandedRuns: ReadonlySet<string>; stats?: (h: Habit) => HabitStats },
): TimelineItem[] {
  const { dayStartMin } = data.settings;
  const stacks = dayStacks(data);
  const endOf = anchorEnds(data);
  const statsOf = opts.stats ?? habitStatsFor(data, today);
  const placed = new Set(stacks.flatMap((s) => s.habits.map((h) => h.id)));
  const orphans = Object.values(data.habits)
    .filter((h) => h.lifecycle !== 'retired' && !placed.has(h.id))
    .sort((a, b) => (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0));

  const known = stacks.map((s) => (s.entry.timeMin === undefined ? undefined : dayRel(s.entry.timeMin, dayStartMin)));
  const now = nowIndex(known, dayRel(nowMin, dayStartMin));
  const prep = prepLinesByEntry(stacks, orphans, today);
  const livePlans = livePlansByEntry(data);
  const plans: (BreakPlan | undefined)[] = stacks.map((s) => livePlans.get(s.entry.id));
  // Folding keeps a day with habits readable around them. Until a habit is past its first day, the
  // whole day the user described shows, so it does not shrink the moment the first habit appears.
  const settled = Object.values(data.habits).some((h) => h.lifecycle !== 'retired' && h.startDate < today);
  const runs = settled
    ? quietRuns(
        stacks,
        stacks.map((s) => (prep.get(s.entry.id)?.length ?? 0) > 0),
        plans.map((p) => p !== undefined),
        now,
      )
    : [];
  const runAt = new Map(runs.map((run) => [run[0], run]));

  const items: TimelineItem[] = [];
  for (let i = 0; i < stacks.length; i++) {
    const stack = stacks[i];
    if (!stack) continue;
    const { entry, habits } = stack;

    // Rule 2: the gap between this entry and the previous one, when both times are known.
    const prevKnown = known[i - 1];
    const thisKnown = known[i];
    const delta = prevKnown !== undefined && thisKnown !== undefined ? Math.max(0, thisKnown - prevKnown) : 0;
    const compressed = delta > COMPRESS_GAP_MIN;
    if (compressed) items.push({ kind: 'gap', minutes: delta });

    const run = runAt.get(i);
    if (run && !opts.expandedRuns.has(entry.id)) {
      items.push({ kind: 'collapsed', entryIds: stacks.slice(run[0], run[1]).map((s) => s.entry.id) });
      i = run[1] - 1;
      continue;
    }

    if (i === now) items.push({ kind: 'now', nowMin });
    const plan = plans[i];
    items.push({
      kind: 'entry',
      entry,
      scheduledToday: entryScheduledOn(entry, today),
      prepLines: prep.get(entry.id) ?? [],
      gapBeforePx: compressed ? 0 : gapPx(delta),
      ...(plan ? { plan: planRow(data, plan, today) } : {}),
    });
    for (const h of habits) items.push(habitItem(data, h, today, endOf, statsOf));
  }

  // Rule 6.
  const wakeMin = wakeEntry(data.entries)?.timeMin;
  const sleepMin = sleepEntry(data.entries)?.timeMin;
  if (wakeMin !== undefined && sleepMin !== undefined) {
    items.push({ kind: 'sleep', minutes: (wakeMin - sleepMin + 1440) % 1440 });
  }
  // Rule 7. The orphans' stats come from statsOf too: a damaged import can leave a thousand of them.
  if (orphans.length > 0) items.push({ kind: 'orphans', habits: orphans.map((habit) => ({ habit, stats: statsOf(habit) })) });
  return items;
}

/** First habit item with stats.today === 'pending' after the now marker; else the first pending habit. */
export function nextUp(items: readonly TimelineItem[]): Id | undefined {
  let afterNow = false;
  let first: Id | undefined;
  for (const it of items) {
    if (it.kind === 'now') afterNow = true;
    if (it.kind !== 'habit' || it.stats.today !== 'pending') continue;
    if (afterNow) return it.habit.id;
    first ??= it.habit.id;
  }
  return first;
}
