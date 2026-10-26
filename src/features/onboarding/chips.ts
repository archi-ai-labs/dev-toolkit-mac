import { vi } from '../../copy/vi';
import { foldVi } from '../../domain/text';
import { DAY_PARTS, dayPartAt, type DayPart } from '../../domain/time';
import type { Id, Minute, Schedule, ScorecardEntry } from '../../domain/types';

// Memory-jogger chips for the list pass (SPEC §4 O2). The row follows the caret's time of day and
// hides chips whose label is already in the day.

// The day parts live in the domain, which also spreads the first-habit suggestions over them.
export { dayPartAt, type DayPart };
export type ChipKey = keyof typeof vi.onboarding.chips;

export interface MemoryChip {
  key: ChipKey;
  label: string;
  location?: string;
  schedule: Schedule;
  kind: ScorecardEntry['kind'];
}

const DAILY: Schedule = { kind: 'daily' };
const WEEKDAYS: Schedule = { kind: 'weekdays' };

const DEFAULTS: Record<ChipKey, { schedule: Schedule; kind: ScorecardEntry['kind'] }> = {
  alarmOff: { schedule: DAILY, kind: 'action' },
  alarmRings: { schedule: DAILY, kind: 'event' },
  brushTeeth: { schedule: DAILY, kind: 'action' },
  glassOfWater: { schedule: DAILY, kind: 'action' },
  makeCoffee: { schedule: DAILY, kind: 'action' },
  breakfast: { schedule: DAILY, kind: 'action' },
  shower: { schedule: DAILY, kind: 'action' },
  leaveHome: { schedule: WEEKDAYS, kind: 'action' },
  sitAtDesk: { schedule: WEEKDAYS, kind: 'action' },
  openLaptop: { schedule: WEEKDAYS, kind: 'action' },
  morningMeeting: { schedule: WEEKDAYS, kind: 'action' },
  lunch: { schedule: DAILY, kind: 'action' },
  closeLaptop: { schedule: WEEKDAYS, kind: 'action' },
  workEnds: { schedule: WEEKDAYS, kind: 'event' },
  arriveHome: { schedule: WEEKDAYS, kind: 'action' },
  changeClothes: { schedule: DAILY, kind: 'action' },
  dinner: { schedule: DAILY, kind: 'action' },
  washDishes: { schedule: DAILY, kind: 'action' },
  chargePhone: { schedule: DAILY, kind: 'action' },
  intoBed: { schedule: DAILY, kind: 'action' },
};

// Roughly in the order they happen, so the first chips are the likeliest next step. Some chips
// (water, shower, teeth) fit more than one part of the day.
const BY_PART: Record<DayPart, readonly ChipKey[]> = {
  morning: [
    'alarmOff',
    'alarmRings',
    'brushTeeth',
    'glassOfWater',
    'shower',
    'makeCoffee',
    'breakfast',
    'leaveHome',
    'sitAtDesk',
    'openLaptop',
    'morningMeeting',
  ],
  work: ['sitAtDesk', 'openLaptop', 'morningMeeting', 'glassOfWater', 'makeCoffee', 'lunch', 'closeLaptop', 'workEnds'],
  evening: [
    'workEnds',
    'arriveHome',
    'changeClothes',
    'shower',
    'dinner',
    'washDishes',
    'brushTeeth',
    'chargePhone',
    'intoBed',
  ],
};

/** The caret entry's time, or the last known time above it. */
export function caretMinute(sorted: readonly ScorecardEntry[], caretId: Id | undefined): Minute | undefined {
  const at = sorted.findIndex((e) => e.id === caretId);
  for (let i = at; i >= 0; i--) {
    const t = sorted[i]?.timeMin;
    if (t !== undefined) return t;
  }
  return undefined;
}

export function chipByKey(key: string): MemoryChip | undefined {
  if (!(key in DEFAULTS)) return undefined;
  const k = key as ChipKey;
  const copy = vi.onboarding.chips[k];
  return {
    key: k,
    label: copy.label,
    location: 'location' in copy ? copy.location : undefined,
    ...DEFAULTS[k],
  };
}

/** Chips for the caret's part of the day (morning when no time is known), minus labels already listed. */
export function chipsFor(
  sorted: readonly ScorecardEntry[],
  caretId: Id | undefined,
  dayStartMin: Minute,
): MemoryChip[] {
  const min = caretMinute(sorted, caretId);
  const part = min === undefined ? 'morning' : dayPartAt(min, dayStartMin);
  const listed = new Set(sorted.map((e) => foldVi(e.label)));
  return BY_PART[part]
    .map((k) => chipByKey(k))
    .filter((c): c is MemoryChip => c !== undefined && !listed.has(foldVi(c.label)));
}

/** Every chip not yet in the day, by part of the day (the "+n" sheet of O2). A chip that fits two parts
 *  shows only under the first, so the sheet lists each once. Parts with nothing left are left out. */
export function chipGroups(sorted: readonly ScorecardEntry[]): { part: DayPart; chips: MemoryChip[] }[] {
  const seen = new Set(sorted.map((e) => foldVi(e.label)));
  return DAY_PARTS.map((part) => ({
    part,
    chips: BY_PART[part]
      .map((k) => chipByKey(k))
      .filter((c): c is MemoryChip => {
        if (c === undefined || seen.has(foldVi(c.label))) return false;
        seen.add(foldVi(c.label));
        return true;
      }),
  })).filter((g) => g.chips.length > 0);
}
