import { isScheduled } from './schedule';
import { SLEEP_ORDER, WAKE_ORDER } from './scorecard';
import { addDays } from './time';
import {
  SCHEMA_VERSION,
  type AppData,
  type CheckIn,
  type CheckIns,
  type DateKey,
  type FourLaws,
  type Habit,
  type Id,
  type Identity,
  type ISODateTime,
  type Minute,
  type OneTimeTask,
  type Rating,
  type Schedule,
  type ScorecardEntry,
} from './types';
import { defaultProgress, defaultSettings } from './validation';

// The "Xem thử với dữ liệu mẫu" profile. SPEC §6. Everything is derived from `today`, the newId
// sequence and `now`, so the same inputs always give the same document.
//
// Histories are written against counted days (days the habit is scheduled), walking back from
// yesterday: counted day 1 is the most recent scheduled day before today. That keeps every
// rhythm state in §6 true whatever weekday `today` is.

const hm = (h: number, m = 0): Minute => h * 60 + m;
const DAILY: Schedule = { kind: 'daily' };
const WEEKDAYS: Schedule = { kind: 'weekdays' };
const TZ_OFFSET_MIN = 420; // the demo person lives in Vietnam

type IdentityKey = 'read' | 'health' | 'code';

const IDENTITIES: { key: IdentityKey; statement: string }[] = [
  { key: 'read', statement: 'đọc sách' },
  { key: 'health', statement: 'giữ sức khỏe' },
  { key: 'code', statement: 'viết code cẩn thận' },
];

interface EntrySeed {
  timeMin: Minute;
  label: string;
  kind: ScorecardEntry['kind'];
  location?: string;
  schedule: Schedule;
  rating: Rating;
  role?: 'wake' | 'sleep';
  oftenRushed?: true;
  ratingNote?: string;
}

/** The weekday Scorecard, rows 1–16 of SPEC §6. */
const ENTRIES: readonly EntrySeed[] = [
  { timeMin: hm(6, 30), label: 'Chuông báo thức reo', kind: 'event', location: 'phòng ngủ', schedule: DAILY, rating: '=', role: 'wake' },
  { timeMin: hm(6, 32), label: 'Lướt điện thoại trên giường', kind: 'action', location: 'phòng ngủ', schedule: DAILY, rating: '-' },
  { timeMin: hm(6, 50), label: 'Đánh răng', kind: 'action', location: 'phòng tắm', schedule: DAILY, rating: '+' },
  { timeMin: hm(7), label: 'Pha cà phê', kind: 'action', location: 'bàn ăn', schedule: DAILY, rating: '=' },
  { timeMin: hm(7, 15), label: 'Ăn sáng cùng gia đình', kind: 'action', location: 'bàn ăn', schedule: DAILY, rating: '+', oftenRushed: true },
  { timeMin: hm(7, 45), label: 'Chạy xe đi làm', kind: 'action', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(8, 30), label: 'Ngồi vào bàn, mở laptop', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(9, 15), label: 'Họp đầu ngày', kind: 'event', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(11, 45), label: 'Gập laptop đi ăn trưa', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(12, 30), label: 'Lướt mạng xã hội sau bữa trưa', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '-' },
  { timeMin: hm(17, 45), label: 'Hết giờ làm', kind: 'event', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(18, 30), label: 'Về đến nhà', kind: 'action', location: 'phòng khách', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(19), label: 'Ăn tối', kind: 'action', location: 'bàn ăn', schedule: DAILY, rating: '+' },
  { timeMin: hm(21), label: 'Xem YouTube trên sofa', kind: 'action', location: 'phòng khách', schedule: DAILY, rating: '-' },
  { timeMin: hm(22, 30), label: 'Lên giường', kind: 'action', location: 'phòng ngủ', schedule: DAILY, rating: '+' },
  {
    timeMin: hm(23, 30),
    label: 'Đi ngủ',
    kind: 'action',
    location: 'phòng ngủ',
    schedule: DAILY,
    rating: '-',
    role: 'sleep',
    ratingNote: 'Muốn ngủ trước 23:00',
  },
];

/** What happened on counted day k (1 = the most recent scheduled day before today). Default: done. */
type Mark = { status: 'more' } | { status: 'skipped'; reason: 'sick' } | { status: 'missed' } | { status: 'unlogged' };

interface HabitSeed {
  key: 'H1' | 'H3' | 'H4' | 'H5';
  identity: IdentityKey;
  /** 1-based row in ENTRIES, or another habit (chained). */
  anchor: { entry: number } | { habit: 'H1' };
  twoMinute: string;
  behavior: string;
  location: string;
  schedule: Schedule;
  startDaysAgo: number;
  marks: Record<number, Mark>;
}

const MORE: Mark = { status: 'more' };
const MISSED: Mark = { status: 'missed' };

const HABITS: readonly HabitSeed[] = [
  {
    // onTrack, pending today, upgrade-eligible; one recovery after the miss on day 20.
    key: 'H1',
    identity: 'read',
    anchor: { entry: 4 },
    twoMinute: 'Mở sách, đọc 1 trang',
    behavior: 'Đọc sách 20 phút',
    location: 'bàn ăn',
    schedule: DAILY,
    startDaysAgo: 40,
    marks: { 3: MORE, 8: MORE, 12: { status: 'skipped', reason: 'sick' }, 15: MORE, 20: MISSED },
  },
  {
    // missedOnce: yesterday confirmed "Không làm".
    key: 'H3',
    identity: 'code',
    anchor: { habit: 'H1' },
    twoMinute: 'Viết 1 dòng vào sổ',
    behavior: 'Ghi lại 1 điều học được hôm qua',
    location: 'bàn ăn',
    schedule: DAILY,
    startDaysAgo: 18,
    marks: { 1: MISSED },
  },
  {
    // missedTwice: the last two counted days confirmed missed; a past double miss
    // three weeks of weekdays earlier was followed by done (one recovery).
    key: 'H4',
    identity: 'health',
    anchor: { entry: 12 },
    twoMinute: 'Trải thảm, giãn cơ 1 động tác',
    behavior: 'Giãn cơ 10 phút',
    location: 'phòng khách',
    schedule: WEEKDAYS,
    startDaysAgo: 30,
    marks: { 1: MISSED, 2: MISSED, 16: MISSED, 17: MISSED },
  },
  {
    // unconfirmed: nothing logged on the last counted day, so it shows as a backfill row.
    key: 'H5',
    identity: 'health',
    anchor: { entry: 13 },
    twoMinute: 'Rót cốc nước để sẵn cạnh giường',
    behavior: 'Uống đủ nước buổi tối',
    location: 'bàn ăn',
    schedule: DAILY,
    startDaysAgo: 10,
    marks: { 1: { status: 'unlogged' } },
  },
];

/** H1's Four Laws (row H2 of SPEC §6) and H4's prep, which shows under "Hết giờ làm" (row 11). */
const H1_OBVIOUS_CUE = 'Đặt sách lên bàn ăn từ tối hôm trước';
const H4_PREP = 'Để thảm tập dựng sẵn cạnh sofa';
const H4_PREP_ENTRY = 11;

const iso = (d: DateKey, hhmm: string): ISODateTime => `${d}T${hhmm}:00.000Z`;

/** Scheduled days from yesterday back to the start date, newest first. */
function countedDays(h: Habit, today: DateKey): DateKey[] {
  const out: DateKey[] = [];
  for (let d = addDays(today, -1); d >= h.startDate; d = addDays(d, -1)) if (isScheduled(h, d)) out.push(d);
  return out;
}

function history(h: Habit, today: DateKey, marks: Record<number, Mark>): CheckIn[] {
  return countedDays(h, today).flatMap((date, i): CheckIn[] => {
    const base = { habitId: h.id, date, loggedAt: iso(date, '12:00'), tzOffsetMin: TZ_OFFSET_MIN };
    const mark = marks[i + 1];
    switch (mark?.status) {
      case undefined:
        return [{ ...base, status: 'done', size: 'twoMinute' }];
      case 'more':
        return [{ ...base, status: 'done', size: 'more' }];
      case 'skipped':
        return [{ ...base, status: 'skipped', reason: mark.reason }];
      case 'missed':
        return [{ ...base, status: 'missed' }];
      case 'unlogged':
        return [];
    }
  });
}

/** Deterministic demo profile for a given `today` (SPEC §6): 16 entries, 3 identities, H1, H3, H4, H5
 *  with the exact rhythm states listed there, valid on every weekday. onboardingStep 'done', ratedAt set. */
export function makeDemoData(today: DateKey, newId: () => Id, now: ISODateTime): AppData {
  // The demo person filled in the Scorecard the day before their first habit.
  const firstDay = addDays(today, -(Math.max(...HABITS.map((h) => h.startDaysAgo)) + 1));
  const setUp = (hhmm: string) => iso(firstDay, hhmm);

  // Ids are drawn in a fixed order: identities, entries, habits, then H1's task.
  const identityIds: Record<IdentityKey, Id> = { read: newId(), health: newId(), code: newId() };
  const identities: Record<Id, Identity> = {};
  IDENTITIES.forEach((seed, i) => {
    const id = identityIds[seed.key];
    identities[id] = { id, statement: seed.statement, order: i + 1, createdAt: setUp('00:20'), updatedAt: setUp('00:20') };
  });

  const entryIds: Id[] = [];
  const entries: Record<Id, ScorecardEntry> = {};
  ENTRIES.forEach((seed, i) => {
    const id = newId();
    entryIds.push(id);
    const order = seed.role === 'wake' ? WAKE_ORDER : seed.role === 'sleep' ? SLEEP_ORDER : WAKE_ORDER * (i + 1);
    entries[id] = {
      id,
      order,
      ...(seed.role ? { role: seed.role } : {}),
      label: seed.label,
      kind: seed.kind,
      timeMin: seed.timeMin,
      ...(seed.location ? { location: seed.location } : {}),
      schedule: seed.schedule,
      rating: seed.rating,
      ...(seed.ratingNote ? { ratingNote: seed.ratingNote } : {}),
      ...(seed.oftenRushed ? { oftenRushed: true } : {}),
      createdAt: setUp('00:10'),
      updatedAt: setUp('00:30'),
    };
  });
  const entryId = (row: number): Id => entryIds[row - 1] ?? '';

  const habitIds: Record<HabitSeed['key'], Id> = { H1: newId(), H3: newId(), H4: newId(), H5: newId() };
  const habits: Record<Id, Habit> = {};
  const checkIns: CheckIns = {};
  for (const seed of HABITS) {
    const id = habitIds[seed.key];
    const startDate = addDays(today, -seed.startDaysAgo);
    const created = iso(addDays(startDate, -1), '13:00');
    let laws: FourLaws = {};
    const tasks: OneTimeTask[] = [];
    if (seed.key === 'H1') {
      const taskId = newId();
      const doneAt = iso(addDays(startDate, -1), '14:00');
      tasks.push({ id: taskId, text: H1_OBVIOUS_CUE, lever: 'obvious', doneAt, createdAt: created });
      laws = {
        motive: 'đầu óc thư thả trước giờ làm',
        obvious: { cue: H1_OBVIOUS_CUE, taskId },
        attractive: { kind: 'bundle', wanted: 'lướt tin 5 phút' },
        satisfying: { reward: 'Gạch chân câu thích nhất' },
      };
    } else if (seed.key === 'H4') {
      laws = { easy: { prep: H4_PREP, attachToEntryId: entryId(H4_PREP_ENTRY) } };
    }
    const h: Habit = {
      id,
      identityId: identityIds[seed.identity],
      behavior: seed.behavior,
      levels: [{ from: startDate, text: seed.twoMinute, reason: 'start' }],
      schedules: [{ from: startDate, value: seed.schedule }],
      startDate,
      anchor:
        'entry' in seed.anchor
          ? { type: 'entry', id: entryId(seed.anchor.entry) }
          : { type: 'habit', id: habitIds[seed.anchor.habit] },
      stackOrder: 1,
      location: seed.location,
      laws,
      tasks,
      lifecycle: 'active',
      pauses: [],
      createdAt: created,
      updatedAt: created,
    };
    habits[id] = h;
    for (const c of history(h, today, seed.marks)) checkIns[`${c.habitId}|${c.date}`] = c;
  }

  return {
    schemaVersion: SCHEMA_VERSION,
    rev: 0,
    createdAt: setUp('00:00'),
    updatedAt: now,
    settings: defaultSettings(),
    identities,
    entries,
    habits,
    checkIns,
    breakPlans: {},
    progress: {
      ...defaultProgress(),
      onboardingStep: 'done',
      listedAt: setUp('00:15'),
      identityAt: setUp('00:20'),
      ratedAt: setUp('00:30'),
      firstHabitPromptAt: setUp('00:35'),
    },
  };
}
