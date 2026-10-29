import { useMemo } from 'react';
import { anchorCandidates } from '../domain/anchors';
import { avoidedTotal, isLive, livePlanFor } from '../domain/breakPlan';
import { feelOn } from '../domain/feel';
import { own } from '../domain/records';
import { reflectHistory, reviewOffered, reviewWeek, weekSummary, type ReflectHistoryItem } from '../domain/review';
import { getCheckIn, habitStats, habitStatsFor, pendingConfirmations } from '../domain/rhythm';
import { sortedEntries } from '../domain/scorecard';
import { previousRun, scorecardDiff } from '../domain/scorecardRuns';
import { weekdayOf } from '../domain/time';
import { buildTimeline } from '../domain/timeline';
import type {
  BreakPlan,
  DateKey,
  Feel,
  Habit,
  HabitDraft,
  HabitStats,
  Id,
  Identity,
  Minute,
  RunDiff,
  ScorecardEntry,
  ScorecardRun,
  WeekSummary,
} from '../domain/types';
import { identitySummaries } from '../domain/votes';
import { useClock } from '../platform/clock';
import { useAppStore } from './appStore';
import { useUIStore } from './uiStore';

// Hooks wrapping domain derivations, each recomputed on what it reads. Habit stats walk each habit's
// days, so they are kept per [data, today] and not redone on the minute tick that moves the day's now
// marker. An id that may come from the route is looked up with `own`, so '#/habit/constructor' finds
// no habit rather than Object's constructor.

export const useData = () => useAppStore((s) => s.data);
export const useSettings = () => useAppStore((s) => s.data.settings);
export const useProgress = () => useAppStore((s) => s.data.progress);

/** Logical today and the current minute, following settings.dayStartMin. */
export function useToday(): { today: DateKey; nowMin: Minute } {
  const dayStartMin = useAppStore((s) => s.data.settings.dayStartMin);
  return useClock(dayStartMin);
}

export function useSortedEntries() {
  const entries = useAppStore((s) => s.data.entries);
  return useMemo(() => sortedEntries(entries), [entries]);
}

export function useActiveIdentities(): Identity[] {
  const identities = useAppStore((s) => s.data.identities);
  return useMemo(
    () => Object.values(identities).filter((i) => !i.archivedAt).sort((a, b) => a.order - b.order),
    [identities],
  );
}

/** habitStatsFor the current document and day: one function for every row of the day, which works each
 *  habit's stats out once and keeps them until the document or the day changes. */
export function useHabitStatsOf(): (h: Habit) => HabitStats {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => habitStatsFor(data, today), [data, today]);
}

export function useTimeline() {
  const data = useData();
  const { today, nowMin } = useToday();
  const expandedRuns = useUIStore((s) => s.expandedRuns);
  const stats = useHabitStatsOf();
  return useMemo(
    () => buildTimeline(data, today, nowMin, { expandedRuns, stats }),
    [data, today, nowMin, expandedRuns, stats],
  );
}

export function useHabit(id: Id | undefined) {
  return useAppStore((s) => (id ? own(s.data.habits, id) : undefined));
}

export function useHabitStats(id: Id | undefined) {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => {
    const h = id ? own(data.habits, id) : undefined;
    return h ? habitStats(data, h, today) : undefined;
  }, [data, id, today]);
}

export function useIdentitySummaries() {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => identitySummaries(data, today), [data, today]);
}

export function useAnchorCandidates(draft: HabitDraft | null) {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => (draft ? anchorCandidates(data, draft, today) : null), [data, draft, today]);
}

export function usePendingConfirmations() {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => pendingConfirmations(data, today), [data, today]);
}

// ---------- break plans (v1.1) ----------

export function usePlan(id: Id | undefined): BreakPlan | undefined {
  return useAppStore((s) => (id ? own(s.data.breakPlans, id) : undefined));
}

export function useLivePlan(entryId: Id | undefined): BreakPlan | undefined {
  const data = useData();
  return useMemo(() => (entryId ? livePlanFor(data, entryId) : undefined), [data, entryId]);
}

export interface PlanSummary {
  plan: BreakPlan;
  entry: ScorecardEntry;
  total: number;
  /** The plan's identity when it is set and not archived. */
  identity?: Identity;
}

/** Live plans whose entry still exists, in day order (for Bản thân and B0). */
export function usePlanSummaries(): PlanSummary[] {
  const data = useData();
  return useMemo(() => {
    const out: PlanSummary[] = [];
    for (const plan of Object.values(data.breakPlans)) {
      const entry = data.entries[plan.entryId];
      if (!isLive(plan) || !entry || entry.archivedAt) continue;
      const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
      out.push({ plan, entry, total: avoidedTotal(plan), identity: identity && !identity.archivedAt ? identity : undefined });
    }
    return out.sort((a, b) => a.entry.order - b.entry.order);
  }, [data]);
}

// ---------- reflection (v1.2, SPEC §14) ----------

/** R1 full mode. Only for week === reviewWeek(today); notes mode reads data.weeklyReviews[week] instead. */
export function useWeekSummary(week: DateKey): WeekSummary {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => weekSummary(data, week, today), [data, week, today]);
}

/** The Ngày foot offer: the week it is for, and whether today is its Sunday (vi.review.offerSunday
 *  rather than vi.review.offer). null while reviewOffered is false. */
export function useReviewOffer(nowMin: Minute): { week: DateKey; sunday: boolean } | null {
  const data = useData();
  const { today } = useToday();
  return useMemo(
    () => (reviewOffered(data, today, nowMin) ? { week: reviewWeek(today), sunday: weekdayOf(today) === 0 } : null),
    [data, today, nowMin],
  );
}

/** The feel choices on a check-off toast: whether that day's check-in is still done (the group hides
 *  once it is not), and its feel, which is the pressed choice. */
export function useCheckInFeel(target: { habitId: Id; date: DateKey } | undefined): { done: boolean; feel?: Feel } {
  const habitId = target?.habitId;
  const date = target?.date;
  const done = useAppStore((s) =>
    habitId !== undefined && date !== undefined ? getCheckIn(s.data.checkIns, habitId, date)?.status === 'done' : false,
  );
  const feel = useAppStore((s) =>
    habitId !== undefined && date !== undefined ? feelOn(s.data.checkIns, habitId, date) : undefined,
  );
  return feel ? { done, feel } : { done };
}

/** Bản thân "Các lần trước", newest first. */
export function useReflectHistory(): ReflectHistoryItem[] {
  const data = useData();
  return useMemo(() => reflectHistory(data), [data]);
}

export interface RunDiffView {
  run: ScorecardRun;
  /** The run S3 compares against; its `on` dates the lead. Absent for the first run. */
  previous?: ScorecardRun;
  diff: RunDiff;
}

/** S3: the stored run, its predecessor and the diff between them. undefined for an unknown id. */
export function useRunDiff(id: Id): RunDiffView | undefined {
  const data = useData();
  return useMemo(() => {
    const run = own(data.scorecardRuns, id);
    if (!run) return undefined;
    const previous = previousRun(data, id);
    return { run, ...(previous ? { previous } : {}), diff: scorecardDiff(data, previous, run) };
  }, [data, id]);
}
