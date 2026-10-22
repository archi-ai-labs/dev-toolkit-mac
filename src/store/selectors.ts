import { useMemo } from 'react';
import { anchorCandidates } from '../domain/anchors';
import { habitStats, pendingConfirmations } from '../domain/rhythm';
import { sortedEntries } from '../domain/scorecard';
import { buildTimeline } from '../domain/timeline';
import type { DateKey, HabitDraft, Id, Identity, Minute } from '../domain/types';
import { identitySummaries } from '../domain/votes';
import { useClock } from '../platform/clock';
import { useAppStore } from './appStore';
import { useUIStore } from './uiStore';

// Hooks wrapping domain derivations. Each recomputes on [data, today, nowMin]; n < 200 items,
// so no finer memoisation is needed.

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

export function useTimeline() {
  const data = useData();
  const { today, nowMin } = useToday();
  const expandedRuns = useUIStore((s) => s.expandedRuns);
  return useMemo(() => buildTimeline(data, today, nowMin, { expandedRuns }), [data, today, nowMin, expandedRuns]);
}

export function useHabit(id: Id | undefined) {
  return useAppStore((s) => (id ? s.data.habits[id] : undefined));
}

export function useHabitStats(id: Id | undefined) {
  const data = useData();
  const { today } = useToday();
  return useMemo(() => {
    const h = id ? data.habits[id] : undefined;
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
