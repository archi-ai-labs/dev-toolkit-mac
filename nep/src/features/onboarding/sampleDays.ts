import { vi } from '../../copy/vi';
import type { ActivityIcon } from '../../domain/activityIcon';
import type { AddEntryInput } from '../../domain/commands';
import { foldVi } from '../../domain/text';
import { dayRel } from '../../domain/time';
import type { Id, Minute, Schedule, ScorecardEntry } from '../../domain/types';
import { chipByKey, type ChipKey } from './chips';

// Sample days for the list pass (SPEC §4 O2, "Ngày mẫu"): a tap fills the day with a fairly complete
// one, to be edited into the user's own. Nothing is rated: that is the user's call on O4.

export type SampleKey = keyof typeof vi.onboarding.samples.days;
type ItemKey = keyof typeof vi.onboarding.samples.items;

/** When an item happens: minutes after waking up, minutes before bed, or a usual clock time. Morning
 *  items follow the user's wake time and evening ones their bed time; the middle of the day keeps the
 *  hours most people keep. No `at`: right after the item before it, without a time. */
type At = { wake: number } | { sleep: number } | { clock: Minute };

interface Item {
  key: ChipKey | ItemKey;
  at?: At;
}

const h = (hour: number, min = 0): At => ({ clock: hour * 60 + min });
const wake = (min: number): At => ({ wake: min });
const sleep = (min: number): At => ({ sleep: min });

const WEEKDAYS: Schedule = { kind: 'weekdays' };
const DAILY: Schedule = { kind: 'daily' };

/** Items that are not chips are daily actions unless listed here. */
const ITEM_SCHEDULE: Partial<Record<ItemKey, Schedule>> = {
  goToClass: WEEKDAYS,
  classStarts: WEEKDAYS,
  library: WEEKDAYS,
  backToRoom: WEEKDAYS,
  readEmail: WEEKDAYS,
  onlineMeeting: WEEKDAYS,
  afternoonWork: WEEKDAYS,
  schoolRun: WEEKDAYS,
  pickUpKid: WEEKDAYS,
};

export const SAMPLE_ICONS: Record<SampleKey, ActivityIcon> = {
  office: 'briefcase',
  student: 'school',
  home: 'laptop',
  parent: 'kid',
};

const SAMPLES: Record<SampleKey, readonly Item[]> = {
  office: [
    { key: 'alarmOff', at: wake(5) },
    { key: 'scrollPhone' },
    { key: 'brushTeeth' },
    { key: 'breakfast', at: wake(45) },
    { key: 'makeCoffee' },
    { key: 'leaveHome', at: wake(75) },
    { key: 'openLaptop', at: h(8, 30) },
    { key: 'morningMeeting', at: h(9) },
    { key: 'lunch', at: h(12) },
    { key: 'nap', at: h(12, 45) },
    { key: 'workEnds', at: h(17, 30) },
    { key: 'arriveHome', at: h(18, 15) },
    { key: 'shower' },
    { key: 'dinner', at: h(19, 15) },
    { key: 'washDishes' },
    { key: 'social', at: sleep(90) },
    { key: 'chargePhone', at: sleep(30) },
    { key: 'intoBed', at: sleep(15) },
  ],
  student: [
    { key: 'alarmOff', at: wake(5) },
    { key: 'brushTeeth' },
    { key: 'breakfast', at: wake(30) },
    { key: 'goToClass', at: wake(50) },
    { key: 'classStarts', at: h(7, 30) },
    { key: 'lunch', at: h(11, 45) },
    { key: 'nap', at: h(12, 30) },
    { key: 'library', at: h(14) },
    { key: 'backToRoom', at: h(17) },
    { key: 'shower' },
    { key: 'dinner', at: h(18, 30) },
    { key: 'homework', at: h(20) },
    { key: 'social', at: sleep(60) },
    { key: 'chargePhone', at: sleep(20) },
    { key: 'intoBed', at: sleep(10) },
  ],
  home: [
    { key: 'alarmOff', at: wake(5) },
    { key: 'scrollPhone' },
    { key: 'brushTeeth' },
    { key: 'makeCoffee', at: wake(30) },
    { key: 'openLaptop', at: wake(60) },
    { key: 'readEmail' },
    { key: 'onlineMeeting', at: h(9, 30) },
    { key: 'cookLunch', at: h(11, 45) },
    { key: 'lunch', at: h(12, 15) },
    { key: 'afternoonWork', at: h(13, 30) },
    { key: 'closeLaptop', at: h(17, 30) },
    { key: 'exercise', at: h(18) },
    { key: 'shower' },
    { key: 'dinner', at: h(19) },
    { key: 'watchMovie', at: sleep(120) },
    { key: 'chargePhone', at: sleep(30) },
    { key: 'intoBed', at: sleep(15) },
  ],
  parent: [
    { key: 'alarmOff', at: wake(5) },
    { key: 'brushTeeth' },
    { key: 'cookBreakfast', at: wake(20) },
    { key: 'kidBreakfast' },
    { key: 'schoolRun', at: wake(75) },
    { key: 'market', at: h(8, 30) },
    { key: 'cleanHouse' },
    { key: 'cookRice', at: h(11) },
    { key: 'lunch', at: h(11, 45) },
    { key: 'nap', at: h(12, 30) },
    { key: 'pickUpKid', at: h(16, 30) },
    { key: 'bathKid' },
    { key: 'cookDinner', at: h(17, 45) },
    { key: 'dinner', at: h(18, 30) },
    { key: 'washDishes' },
    { key: 'kidToBed', at: sleep(90) },
    { key: 'chargePhone', at: sleep(30) },
    { key: 'intoBed', at: sleep(15) },
  ],
};

export const SAMPLE_KEYS = Object.keys(SAMPLES) as SampleKey[];

/** Two timed items are at least this far apart, so a usual hour never lands before the morning above it. */
const STEP_MIN = 5;

function itemEntry(key: ChipKey | ItemKey): {
  label: string;
  location?: string;
  schedule: Schedule;
  kind: ScorecardEntry['kind'];
} {
  const chip = chipByKey(key);
  if (chip) return chip;
  const copy = vi.onboarding.samples.items[key as ItemKey];
  return {
    label: copy.label,
    location: 'location' in copy ? copy.location : undefined,
    schedule: ITEM_SCHEDULE[key as ItemKey] ?? DAILY,
    kind: 'action',
  };
}

/**
 * The entries a sample day adds to the day as it stands, each with the entry it goes after, in the
 * order they are to be added. Nothing before both bookends have a time.
 * - An item already in the day (same label without accents or case) is left out; what the user told
 *   stays as it is.
 * - Times run forward: each timed item is at least 5 minutes after the one before it, and one that
 *   would reach bed time goes without a time.
 * - The sample's items fall between the user's own entries by time; an entry without a time counts as
 *   at the time of the one above it, and on a tie the user's entry comes first.
 */
export function sampleDayInputs(
  key: SampleKey,
  sorted: readonly ScorecardEntry[],
  dayStartMin: Minute,
  newId: () => Id,
): AddEntryInput[] {
  const wakeEntry = sorted.find((e) => e.role === 'wake');
  const sleepEntry = sorted.find((e) => e.role === 'sleep');
  if (wakeEntry?.timeMin === undefined || sleepEntry?.timeMin === undefined) return [];
  const rel = (m: Minute) => dayRel(m, dayStartMin);
  const abs = (r: number) => (r + dayStartMin) % 1440;
  const wakeAt = rel(wakeEntry.timeMin);
  const sleepAt = rel(sleepEntry.timeMin);
  const listed = new Set(sorted.map((e) => foldVi(e.label)));

  const sample: { at: number; input: AddEntryInput & { id: Id } }[] = [];
  let prev = wakeAt;
  for (const item of SAMPLES[key]) {
    const entry = itemEntry(item.key);
    if (listed.has(foldVi(entry.label))) continue;
    let timeMin: Minute | undefined;
    if (item.at) {
      const wanted =
        'wake' in item.at ? wakeAt + item.at.wake : 'sleep' in item.at ? sleepAt - item.at.sleep : rel(item.at.clock);
      const at = Math.max(wanted, prev + STEP_MIN);
      if (at < sleepAt) {
        timeMin = abs(at);
        prev = at;
      }
    }
    sample.push({ at: prev, input: { id: newId(), ...entry, ...(timeMin === undefined ? {} : { timeMin }) } });
  }

  let last = wakeAt;
  const own = sorted
    .filter((e) => !e.role)
    .map((e) => {
      if (e.timeMin !== undefined) last = rel(e.timeMin);
      return { at: last, id: e.id };
    });

  const out: AddEntryInput[] = [];
  let afterId = wakeEntry.id;
  let i = 0;
  let j = 0;
  while (i < sample.length || j < own.length) {
    const s = sample[i];
    const o = own[j];
    if (s && (!o || s.at < o.at)) {
      out.push({ ...s.input, afterId });
      afterId = s.input.id;
      i++;
    } else if (o) {
      afterId = o.id;
      j++;
    }
  }
  return out;
}
