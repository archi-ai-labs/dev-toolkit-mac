import { FIRST_REVIEW_DAYS } from './breakPlan';
import { reviewWeek } from './review';
import { isScheduled } from './schedule';
import { SLEEP_ORDER, WAKE_ORDER } from './scorecard';
import { snapshotEntries } from './scorecardRuns';
import { addDays } from './time';
import {
  SCHEMA_VERSION,
  type AppData,
  type BreakFeeling,
  type BreakNeed,
  type BreakPlan,
  type CheckIn,
  type CheckIns,
  type DateKey,
  type Feel,
  type FourLaws,
  type Habit,
  type Id,
  type Identity,
  type ISODateTime,
  type Minute,
  type OneTimeTask,
  type PlanEvent,
  type PlanTask,
  type Rating,
  type Schedule,
  type ScorecardEntry,
  type ScorecardRun,
  type ScorecardRunEntry,
  type WeeklyReview,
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

/** The weekday Scorecard, rows 1–20 of SPEC §6. Rows 9, 11, 13 and 14 fill the working day hour by hour
 *  (2026-10-24), so the sky on Ngày has every part of the day to show. */
const ENTRIES: readonly EntrySeed[] = [
  { timeMin: hm(6, 30), label: 'Chuông báo thức reo', kind: 'event', location: 'phòng ngủ', schedule: DAILY, rating: '=', role: 'wake' },
  { timeMin: hm(6, 32), label: 'Lướt điện thoại trên giường', kind: 'action', location: 'phòng ngủ', schedule: DAILY, rating: '-' },
  { timeMin: hm(6, 50), label: 'Đánh răng', kind: 'action', location: 'phòng tắm', schedule: DAILY, rating: '+' },
  { timeMin: hm(7), label: 'Pha cà phê', kind: 'action', location: 'bàn ăn', schedule: DAILY, rating: '=' },
  { timeMin: hm(7, 15), label: 'Ăn sáng cùng gia đình', kind: 'action', location: 'bàn ăn', schedule: DAILY, rating: '+', oftenRushed: true },
  { timeMin: hm(7, 45), label: 'Chạy xe đi làm', kind: 'action', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(8, 30), label: 'Ngồi vào bàn, mở laptop', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(9, 15), label: 'Họp đầu ngày', kind: 'event', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(10), label: 'Pha trà giữa buổi', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '+' },
  { timeMin: hm(11, 45), label: 'Gập laptop đi ăn trưa', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(12), label: 'Ăn trưa cùng đồng nghiệp', kind: 'action', location: 'quán cơm', schedule: WEEKDAYS, rating: '+' },
  { timeMin: hm(12, 30), label: 'Lướt mạng xã hội sau bữa trưa', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '-' },
  { timeMin: hm(14), label: 'Họp nhóm buổi chiều', kind: 'event', location: 'văn phòng', schedule: WEEKDAYS, rating: '=' },
  { timeMin: hm(16), label: 'Đứng dậy rót nước', kind: 'action', location: 'văn phòng', schedule: WEEKDAYS, rating: '+' },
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
  key: 'H1' | 'H3' | 'H4' | 'H5' | 'H6' | 'H7';
  identity: IdentityKey;
  /** 1-based row in ENTRIES, or another habit (chained). */
  anchor: { entry: number } | { habit: 'H1' };
  twoMinute: string;
  behavior: string;
  location: string;
  schedule: Schedule;
  startDaysAgo: number;
  marks: Record<number, Mark>;
  /** v1.2 Goldilocks feel on a done counted day (SPEC §14.3 demo additions). */
  feels?: Record<number, Feel>;
}

const MORE: Mark = { status: 'more' };
const MISSED: Mark = { status: 'missed' };

const HABITS: readonly HabitSeed[] = [
  {
    // onTrack, pending today, upgrade-eligible; one recovery after the miss on day 20. Felt light twice
    // in a row, so Mức words the offer as "Bản 2 phút vốn nhẹ là đúng ý…"; not asked again this week.
    key: 'H1',
    identity: 'read',
    anchor: { entry: 4 },
    twoMinute: 'Mở sách, đọc 1 trang',
    behavior: 'Đọc sách 20 phút',
    location: 'bàn ăn',
    schedule: DAILY,
    startDaysAgo: 40,
    marks: { 3: MORE, 8: MORE, 12: { status: 'skipped', reason: 'sick' }, 15: MORE, 20: MISSED },
    feels: { 2: 'light', 9: 'light', 16: 'right' },
  },
  {
    // missedOnce: yesterday confirmed "Không làm". Felt heavy last time, so Mức offers only the shrink.
    key: 'H3',
    identity: 'code',
    anchor: { habit: 'H1' },
    twoMinute: 'Viết 1 dòng vào sổ',
    behavior: 'Ghi lại 1 điều học được hôm qua',
    location: 'bàn ăn',
    schedule: DAILY,
    startDaysAgo: 18,
    marks: { 1: MISSED },
    feels: { 2: 'heavy', 6: 'heavy' },
  },
  {
    // missedTwice: the last two counted days confirmed missed; a past double miss
    // three weeks of weekdays earlier was followed by done (one recovery).
    key: 'H4',
    identity: 'health',
    anchor: { entry: 16 },
    twoMinute: 'Trải thảm, giãn cơ 1 động tác',
    behavior: 'Giãn cơ 10 phút',
    location: 'phòng khách',
    schedule: WEEKDAYS,
    startDaysAgo: 30,
    marks: { 1: MISSED, 2: MISSED, 16: MISSED, 17: MISSED },
  },
  {
    // unconfirmed: nothing logged on the last counted day, so it shows as a backfill row. Its one feel
    // is older than a week, so today's check-off asks again.
    key: 'H5',
    identity: 'health',
    anchor: { entry: 17 },
    twoMinute: 'Rót cốc nước để sẵn cạnh giường',
    behavior: 'Uống đủ nước buổi tối',
    location: 'bàn ăn',
    schedule: DAILY,
    startDaysAgo: 10,
    marks: { 1: { status: 'unlogged' } },
    feels: { 9: 'right' },
  },
  {
    // onTrack on weekdays, mid-morning: keeps the working day's rows from folding into "n việc khác".
    key: 'H6',
    identity: 'code',
    anchor: { entry: 9 },
    twoMinute: 'Đọc lại 1 đoạn code của mình',
    behavior: 'Đọc lại code của mình 15 phút',
    location: 'văn phòng',
    schedule: WEEKDAYS,
    startDaysAgo: 14,
    marks: {},
  },
  {
    // onTrack with one miss and a recovery, after the afternoon meeting.
    key: 'H7',
    identity: 'health',
    anchor: { entry: 13 },
    twoMinute: 'Đứng dậy đi 100 bước',
    behavior: 'Đi bộ 10 phút sau họp',
    location: 'hành lang',
    schedule: WEEKDAYS,
    startDaysAgo: 21,
    marks: { 5: MISSED },
  },
];

/** H1's Four Laws (row H2 of SPEC §6) and H4's prep, which shows under "Hết giờ làm" (row 15). */
const H1_OBVIOUS_CUE = 'Đặt sách lên bàn ăn từ tối hôm trước';
const H4_PREP = 'Để thảm tập dựng sẵn cạnh sofa';
const H4_PREP_ENTRY = 15;

const iso = (d: DateKey, hhmm: string): ISODateTime => `${d}T${hhmm}:00.000Z`;

const pad2 = (n: number) => String(n).padStart(2, '0');

/** The instant of local time `localMin` on day `d` for the demo person (UTC+7), as an ISO string. */
function localIso(d: DateKey, localMin: Minute): ISODateTime {
  const utc = localMin - TZ_OFFSET_MIN;
  const m = (utc + 1440) % 1440;
  return iso(utc < 0 ? addDays(d, -1) : d, `${pad2(Math.floor(m / 60))}:${pad2(m % 60)}`);
}

/** Break plans P1 and P2 (SPEC §13.8 "Demo plans"). Days are counted back from today; both entries are
 *  daily, so every state holds whatever weekday today is:
 *  P1: review due, no two-slips check, one recovery (slip on −4, avoided on −3), row line = review.
 *  P2: two-slips check due (slips on −2 and −1), review not due, a pending task, row line = check. */
interface PlanSeed {
  /** 1-based rows in ENTRIES. */
  entry: number;
  cueEntry: number;
  identity: IdentityKey;
  startDaysAgo: number;
  /** Local minute of day around which the person logs. */
  aroundMin: Minute;
  feelings: BreakFeeling[];
  need: BreakNeed;
  statement?: BreakPlan['statement'];
  invisible: { text: string; doneDaysAgo?: number }[];
  difficult: { text: string; doneDaysAgo?: number }[];
  unattractive?: BreakPlan['unattractive'];
  unsatisfying?: BreakPlan['unsatisfying'];
  /** Avoided events per day ago. */
  avoided: Record<number, number>;
  slips: { daysAgo: number; note: string }[];
}

const PLANS: readonly PlanSeed[] = [
  {
    entry: 2,
    cueEntry: 1,
    identity: 'health',
    startDaysAgo: 9,
    aroundMin: hm(6, 35),
    feelings: ['tired'],
    need: 'rest',
    statement: { kind: 'iAmNot', text: 'lướt điện thoại trước khi ra khỏi giường' },
    invisible: [{ text: 'Chuyển cục sạc ra khỏi phòng ngủ', doneDaysAgo: 8 }],
    difficult: [{ text: 'Đăng xuất mạng xã hội, không lưu mật khẩu', doneDaysAgo: 7 }],
    unattractive: { pointAndCall: 'Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn.' },
    // 14 in all, none on −4.
    avoided: { 9: 1, 8: 2, 7: 2, 6: 2, 5: 2, 3: 2, 2: 2, 1: 1 },
    slips: [{ daysAgo: 4, note: 'vừa tắt báo thức' }],
  },
  {
    entry: 18,
    cueEntry: 17,
    identity: 'read',
    startDaysAgo: 5,
    aroundMin: hm(21, 5),
    feelings: [],
    need: 'stress',
    invisible: [],
    difficult: [{ text: 'Tắt tự động phát tập tiếp theo' }],
    unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' },
    avoided: { 5: 1, 4: 1 },
    slips: [
      { daysAgo: 2, note: 'vừa ăn tối xong' },
      { daysAgo: 1, note: 'mệt sau giờ làm' },
    ],
  },
];

function demoPlan(seed: PlanSeed, today: DateKey, newId: () => Id, ids: { entry: (row: number) => Id; identity: Id }): BreakPlan {
  const id = newId();
  const day = (ago: number) => addDays(today, -ago);
  const startDate = day(seed.startDaysAgo);
  const createdAt = localIso(startDate, seed.aroundMin - 30);
  const tasks = (list: PlanSeed['invisible']): PlanTask[] =>
    list.map(({ text, doneDaysAgo }) => ({
      id: newId(),
      text,
      ...(doneDaysAgo === undefined ? {} : { doneAt: localIso(day(doneDaysAgo), hm(20)) }),
      createdAt,
    }));
  const invisible = tasks(seed.invisible);
  const difficult = tasks(seed.difficult);
  const events: PlanEvent[] = [
    ...Object.entries(seed.avoided).flatMap(([ago, n]) =>
      Array.from({ length: n }, (_, i): PlanEvent => ({
        date: day(Number(ago)),
        at: localIso(day(Number(ago)), seed.aroundMin + 10 * i),
        type: 'avoided',
      })),
    ),
    ...seed.slips.map(
      ({ daysAgo, note }): PlanEvent => ({
        date: day(daysAgo),
        at: localIso(day(daysAgo), seed.aroundMin + 25),
        type: 'slip',
        cueNote: note,
      }),
    ),
  ].sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.at < b.at ? -1 : a.at > b.at ? 1 : 0));
  const stamps = [createdAt, ...events.map((e) => e.at), ...[...invisible, ...difficult].flatMap((t) => (t.doneAt ? [t.doneAt] : []))];
  return {
    id,
    entryId: ids.entry(seed.entry),
    identityId: ids.identity,
    ...(seed.statement ? { statement: seed.statement } : {}),
    cue: { precedingEntryId: ids.entry(seed.cueEntry), feelings: seed.feelings },
    need: seed.need,
    invisible,
    difficult,
    ...(seed.unattractive ? { unattractive: seed.unattractive } : {}),
    ...(seed.unsatisfying ? { unsatisfying: seed.unsatisfying } : {}),
    events,
    reviews: [],
    startDate,
    status: 'active',
    reviewOn: addDays(startDate, FIRST_REVIEW_DAYS),
    createdAt,
    updatedAt: stamps.reduce((a, b) => (a > b ? a : b)),
  };
}

/** The baseline the demo person rated on firstDay differs from today's day (SPEC §14.3 R0): "Về đến
 *  nhà" was not in it yet, "Xem điện thoại lúc ăn sáng" (−) was, after row 5, and rows 17 "Ăn tối"
 *  and 19 "Lên giường" were rated =. */
const R0_WITHOUT_ROW = 16;
const R0_GONE = { label: 'Xem điện thoại lúc ăn sáng', rating: '-' as const, afterRow: 5 };
const R0_NEUTRAL_ROWS: readonly number[] = [17, 19];
const R1_DAYS_AGO = 30;

/** R0, the gone entry's id and R1 are drawn in that order, after every other id. */
function demoRuns(data: AppData, firstDay: DateKey, today: DateKey, newId: () => Id): Record<Id, ScorecardRun> {
  const current = snapshotEntries(data);
  const r0Id = newId();
  const goneId = newId();
  const r1Id = newId();
  // current[i] is row i + 1 of ENTRIES.
  const r0Entries = current.flatMap((e, i): ScorecardRunEntry[] => {
    const row = i + 1;
    if (row === R0_WITHOUT_ROW) return [];
    const then = R0_NEUTRAL_ROWS.includes(row) ? { ...e, rating: '=' as const } : e;
    return row === R0_GONE.afterRow ? [then, { id: goneId, label: R0_GONE.label, rating: R0_GONE.rating }] : [then];
  });
  const r1On = addDays(today, -R1_DAYS_AGO);
  return {
    [r0Id]: { id: r0Id, kind: 'baseline', on: firstDay, at: iso(firstDay, '00:30'), entries: r0Entries },
    [r1Id]: { id: r1Id, kind: 'rerun', on: r1On, at: localIso(r1On, hm(20)), entries: current },
  };
}

/** Last review week's notes (the week before the current review week), quoted back on R1. */
function demoReviews(today: DateKey): Record<DateKey, WeeklyReview> {
  const week = addDays(reviewWeek(today), -7);
  return {
    [week]: {
      week,
      at: localIso(addDays(week, 6), hm(21)),
      helped: 'Để sách sẵn trên bàn ăn từ tối',
      hard: 'Hai tối về muộn, quên giãn cơ',
      next: 'Giãn cơ ngay khi thay quần áo',
    },
  };
}

/** Scheduled days from yesterday back to the start date, newest first. */
function countedDays(h: Habit, today: DateKey): DateKey[] {
  const out: DateKey[] = [];
  for (let d = addDays(today, -1); d >= h.startDate; d = addDays(d, -1)) if (isScheduled(h, d)) out.push(d);
  return out;
}

function history(h: Habit, today: DateKey, marks: Record<number, Mark>, feels: Record<number, Feel> = {}): CheckIn[] {
  return countedDays(h, today).flatMap((date, i): CheckIn[] => {
    const base = { habitId: h.id, date, loggedAt: iso(date, '12:00'), tzOffsetMin: TZ_OFFSET_MIN };
    const mark = marks[i + 1];
    const feel = feels[i + 1];
    const felt = feel === undefined ? {} : { feel };
    switch (mark?.status) {
      case undefined:
        return [{ ...base, status: 'done', size: 'twoMinute', ...felt }];
      case 'more':
        return [{ ...base, status: 'done', size: 'more', ...felt }];
      case 'skipped':
        return [{ ...base, status: 'skipped', reason: mark.reason }];
      case 'missed':
        return [{ ...base, status: 'missed' }];
      case 'unlogged':
        return [];
    }
  });
}

/** Deterministic demo profile for a given `today` (SPEC §6): 20 entries, 3 identities, H1, H3 to H7
 *  with the exact rhythm states listed there, break plans P1, P2 (SPEC §13.8), and the v1.2 feels,
 *  runs R0 and R1 and last week's review (SPEC §14.3), valid on every weekday. onboardingStep 'done',
 *  ratedAt set. */
export function makeDemoData(today: DateKey, newId: () => Id, now: ISODateTime): AppData {
  // The demo person filled in the Scorecard the day before their first habit.
  const firstDay = addDays(today, -(Math.max(...HABITS.map((h) => h.startDaysAgo)) + 1));
  const setUp = (hhmm: string) => iso(firstDay, hhmm);

  // Ids are drawn in a fixed order: identities, entries, habits, H1's task, then each plan and its tasks.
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

  const habitIds: Record<HabitSeed['key'], Id> = {
    H1: newId(),
    H3: newId(),
    H4: newId(),
    H5: newId(),
    H6: newId(),
    H7: newId(),
  };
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
    for (const c of history(h, today, seed.marks, seed.feels)) checkIns[`${c.habitId}|${c.date}`] = c;
  }

  const breakPlans: Record<Id, BreakPlan> = {};
  for (const seed of PLANS) {
    const p = demoPlan(seed, today, newId, { entry: entryId, identity: identityIds[seed.identity] });
    breakPlans[p.id] = p;
  }

  const data: AppData = {
    schemaVersion: SCHEMA_VERSION,
    rev: 0,
    createdAt: setUp('00:00'),
    updatedAt: now,
    settings: defaultSettings(),
    identities,
    entries,
    habits,
    checkIns,
    breakPlans,
    progress: {
      ...defaultProgress(),
      onboardingStep: 'done',
      listedAt: setUp('00:15'),
      identityAt: setUp('00:20'),
      ratedAt: setUp('00:30'),
      firstHabitPromptAt: setUp('00:35'),
    },
    weeklyReviews: demoReviews(today),
    scorecardRuns: {},
  };
  // v1.2 demo additions (SPEC §14.3): drawn after every existing id, so none of those moves.
  return { ...data, scorecardRuns: demoRuns(data, firstDay, today, newId) };
}
