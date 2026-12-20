// Domain types for Nếp. Source of truth: docs/SPEC.md §7, §13.3 (v1.1) and §14.3 (v1.2).
// Pure data only. Everything persisted lives in AppData; everything in the
// "derived" section is recomputed and never stored.

import type { EntryIcon } from './activityIcon';

// ---------- primitives ----------
export type Id = string; // uuid v4 (crypto.randomUUID, getRandomValues fallback)
export type ISODateTime = string; // Date#toISOString()
export type DateKey = string; // 'YYYY-MM-DD', civil date of the LOGICAL local day
export type Minute = number; // 0..1439 since local midnight
export type Weekday = 0 | 1 | 2 | 3 | 4 | 5 | 6; // 0 = Chủ nhật (JS getDay numbering)
export type Rating = '+' | '-' | '=';

export type Schedule =
  | { kind: 'daily' }
  | { kind: 'weekdays' } // T2–T6
  | { kind: 'weekends' } // T7, CN
  | { kind: 'custom'; days: Weekday[] }; // non-empty, unique, sorted ascending

export interface Dated<T> {
  from: DateKey;
  value: T;
}

// ---------- identity ----------
export interface Identity {
  id: Id;
  statement: string; // text after "Tôi là người ", e.g. "đọc sách"
  desiredOutcome?: string;
  order: number;
  archivedAt?: ISODateTime;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- scorecard: a typical-day template ----------
export interface ScorecardEntry {
  id: Id;
  order: number; // sparse; the only source of sequence
  role?: 'wake' | 'sleep'; // exactly one each; wake first, sleep last; undeletable
  label: string;
  kind: 'action' | 'event';
  timeMin?: Minute;
  durationMin?: number;
  location?: string;
  schedule: Schedule;
  rating: Rating | null;
  ratingNote?: string;
  oftenRushed?: boolean;
  icon?: EntryIcon; // picked by the user; absent: the one the label names (activityIcon.ts). Never on a bookend
  archivedAt?: ISODateTime;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- built habit ----------
export type AnchorRef = { type: 'entry'; id: Id } | { type: 'habit'; id: Id };

export interface OneTimeTask {
  id: Id;
  text: string;
  lever: 'obvious' | 'easy';
  doneAt?: ISODateTime;
  createdAt: ISODateTime;
}

export interface FourLaws {
  motive?: string; // shown as "Mong muốn"
  obvious?: { cue: string; taskId?: Id };
  attractive?: { kind: 'bundle'; wanted: string } | { kind: 'reframe'; text: string };
  easy?: { prep: string; attachToEntryId?: Id; taskId?: Id };
  satisfying?: { reward: string };
}

export interface HabitLevel {
  from: DateKey;
  text: string; // the two-minute bar in force from `from`
  reason: 'start' | 'shrink' | 'upgrade';
}

export type HabitLifecycle = 'active' | 'paused' | 'retired';

export interface Habit {
  id: Id;
  identityId: Id;
  behavior: string; // full version ("Khi đã quen")
  levels: HabitLevel[]; // non-empty; ascending by from; last = current
  schedules: Dated<Schedule>[]; // non-empty; schedules[0].from === startDate
  startDate: DateKey;
  anchor: AnchorRef;
  stackOrder: number; // among habits with the same anchor
  location: string;
  timeMin?: Minute; // undefined = inherit anchor end
  laws: FourLaws;
  tasks: OneTimeTask[];
  lifecycle: HabitLifecycle;
  pauses: { from: DateKey; to?: DateKey }[]; // paused on d iff from <= d < (to ?? ∞)
  icon?: EntryIcon; // picked by the user; absent: the one its text names (activityIcon.ts)
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  retiredAt?: ISODateTime;
}

// ---------- tracking ----------
export type CheckInKey = `${Id}|${DateKey}`;
export type SkipReason = 'sick' | 'rest' | 'travel' | 'other';
export type DoneSize = 'twoMinute' | 'more';

interface CheckInBase {
  habitId: Id;
  date: DateKey;
  loggedAt: ISODateTime;
  tzOffsetMin: number;
}
/** Goldilocks feel rating (v1.2, SPEC §14.3): Nhẹ quá / Vừa sức / Nặng quá. */
export type Feel = 'light' | 'right' | 'heavy';

export type CheckIn =
  | (CheckInBase & { status: 'done'; size: DoneSize; feel?: Feel; feelAsked?: true })
  | (CheckInBase & { status: 'skipped'; reason: SkipReason })
  | (CheckInBase & { status: 'missed' }); // user-confirmed "Không làm"
// No check-in on a counted past day:
//   within backfill window -> 'unconfirmed' (derived); older -> implicit miss (derived).
// feelAsked: the check-off toast (or the sheet's own Đã làm) asked about this day. It lives on the
// check-in so that undo of the check-off removes it with the check-in.

export type CheckIns = Record<CheckInKey, CheckIn>;

// ---------- break plan (v1.1, SPEC §13.3) ----------
export type BreakFeeling = 'tired' | 'bored' | 'stressed' | 'anxious' | 'lonely' | 'neutral';
export type BreakNeed = 'stress' | 'rest' | 'entertainment' | 'connection' | 'avoidance' | 'other';
/** The four inverted laws, in law order. Also the edit route parts and the lever buttons. */
export type BreakLever = 'hide' | 'attract' | 'block' | 'contract';
export type PlanTaskLever = 'hide' | 'block';

export interface PlanTask {
  id: Id;
  text: string;
  doneAt?: ISODateTime;
  createdAt: ISODateTime;
}

export interface PlanEvent {
  date: DateKey; // logical day (settings.dayStartMin)
  at: ISODateTime;
  type: 'avoided' | 'slip';
  cueNote?: string; // slip only
}

export interface PlanReview {
  on: DateKey;
  at?: ISODateTime; // when it was recorded: the next review counts the events after it (afterReview)
  helped?: BreakLever | 'unsure';
  cue?: 'present' | 'less' | 'gone';
}

export interface BreakPlan {
  id: Id;
  entryId: Id; // the '−' entry
  identityId?: Id;
  statement?: { kind: 'iAm' | 'iAmNot'; text: string };
  cue: { precedingEntryId?: Id; feelings: BreakFeeling[]; people?: string };
  need?: BreakNeed;
  needNote?: string; // kept only with need === 'other'
  invisible: PlanTask[]; // lever 'hide' (Khó thấy hơn)
  difficult: PlanTask[]; // lever 'block' (Khó làm hơn)
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  replacementHabitId?: Id;
  events: PlanEvent[]; // ascending by (date, at)
  reviews: PlanReview[]; // ascending by on
  startDate: DateKey;
  status: 'active' | 'ended';
  reviewOn?: DateKey; // present iff status === 'active'
  slipCheckAckOn?: DateKey; // the latest slip when "Để sau" or a lever was chosen on the check
  endedAt?: ISODateTime; // present iff status === 'ended'
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- weekly review (v1.2, SPEC §14.3) ----------
export interface WeeklyReview {
  week: DateKey; // Monday of the reviewed week (logical days); also the record key
  at: ISODateTime; // last saved
  helped?: string; // "Điều gì đã giúp bạn trong tuần qua?"
  hard?: string; // "Điều gì làm bạn thấy khó?"
  next?: string; // "Tuần tới bạn muốn thử chỉnh gì?"
}

// ---------- Scorecard runs (v1.2, SPEC §14.3) ----------
export interface ScorecardRunEntry {
  id: Id; // the ScorecardEntry id at the time
  label: string;
  rating: Rating | null;
  role?: 'wake' | 'sleep';
}
export interface ScorecardRun {
  id: Id;
  kind: 'baseline' | 'rerun'; // 'baseline' = the first run in the document
  on: DateKey; // logical day it was recorded
  at: ISODateTime;
  entries: ScorecardRunEntry[]; // non-archived entries in day order, bookends included; never empty
}

// ---------- break plan draft (in memory only; never persisted or exported) ----------
export type BreakStep = 'cue' | 'levers' | 'review';
export interface BreakDraft {
  entryId: Id;
  identityId?: Id; // undefined = "Chưa rõ, để sau" (the default)
  precedingEntryId?: Id;
  feelings: BreakFeeling[];
  people?: string;
  need?: BreakNeed;
  needNote?: string;
  hide: string[]; // task texts, in the order chosen
  block: string[];
  statementKind: 'iAm' | 'iAmNot'; // default 'iAmNot'
  statementText?: string;
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  startedAt: ISODateTime;
}

// ---------- settings + document ----------
export interface Settings {
  dayStartMin: Minute; // default 240
  theme: 'system' | 'light' | 'dark'; // default 'system'
  haptics: boolean; // default true
  sound: boolean; // default true: a pencil's sound when something is logged (SPEC §9 "Sound")
  skyMotion: boolean; // default true: Ngày's sky moves (clouds, birds, stars); off stills it
  reminderMin?: Minute; // the evening reminder's time once the user set one (SPEC §4 T3b); unset shows a default
  handedness: 'right' | 'left'; // default 'right'
  backfillDays: number; // default 7
  anchorThreshold: { window: number; minDone: number }; // 14 / 10
  upgradeThreshold: { window: number; minDone: number; minDaysOnLevel: number }; // 14 / 12 / 21
}

export type OnboardingStep = 'welcome' | 'list' | 'identity' | 'rate' | 'summary' | 'done';

export interface Progress {
  onboardingStep: OnboardingStep;
  listedAt?: ISODateTime;
  identityAt?: ISODateTime;
  ratedAt?: ISODateTime; // finished or deferred
  firstHabitPromptAt?: ISODateTime;
  lastExportAt?: ISODateTime;
  backfillDismissedOn?: DateKey;
  awayDeclinedOn?: DateKey; // "Ghi từng ngày" on the away card: the per-day card for the rest of that day
  reminderAskedOn?: DateKey; // the day the one-time reminder card on Ngày was answered
  backupReminderDismissedOn?: DateKey;
  rhythmAck: Record<Id, DateKey>; // "Giữ nguyên, hôm nay tôi làm"
  reviewDismissedWeek?: DateKey; // "Để sau" on the Ngày review offer, or leaving R1 unsaved
  feelAskedOn?: DateKey; // the logical day the app last asked about a feel: one ask a day across habits
}

export const SCHEMA_VERSION = 3 as const;

export interface AppData {
  schemaVersion: typeof SCHEMA_VERSION;
  rev: number;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  settings: Settings;
  identities: Record<Id, Identity>;
  entries: Record<Id, ScorecardEntry>;
  habits: Record<Id, Habit>;
  checkIns: CheckIns;
  breakPlans: Record<Id, BreakPlan>;
  progress: Progress;
  weeklyReviews: Record<DateKey, WeeklyReview>;
  scorecardRuns: Record<Id, ScorecardRun>;
}

export interface BackupFile {
  kind: 'nep-backup';
  format: 1;
  appVersion: string;
  exportedAt: ISODateTime;
  data: AppData;
}

// ---------- wizard draft (key nep:draft; never exported) ----------
export type WizardStep = 'identity' | 'behavior' | 'tiny' | 'anchor' | 'review';
export interface HabitDraft {
  mode: 'create' | 'reanchor';
  reanchorHabitId?: Id;
  anchor?: AnchorRef;
  anchorRushed?: boolean;
  identity?: { existingId: Id } | { statement: string; desiredOutcome?: string };
  behavior?: string;
  schedule?: Schedule;
  twoMinute?: string;
  location?: string;
  timeMin?: Minute;
  laws: FourLaws;
  dismissed: string[]; // DraftWarning codes the user kept ("Giữ nguyên"); never re-shown in this draft
  /** A replacement habit started from a break plan (SPEC §13.4 hand-off). */
  breakPlanId?: Id;
  startedAt: ISODateTime;
}

// ---------- command plumbing ----------
/** Everything a pure command may know about "now". Built only by platform/clock. */
export interface Ctx {
  now: ISODateTime;
  today: DateKey; // logical today (respects settings.dayStartMin)
  nowMin: Minute;
  tzOffsetMin: number;
  newId: () => Id;
}
export type Command<I> = (data: AppData, input: I, ctx: Ctx) => AppData;

// ---------- derived (never persisted) ----------
export type DayStatus = 'done' | 'skipped' | 'missed' | 'implicitMiss' | 'unconfirmed' | 'notCounted';
export type TodayState = 'notScheduled' | 'beforeStart' | 'paused' | 'pending' | 'done' | 'skipped';
export type RhythmState = 'onTrack' | 'unconfirmed' | 'missedOnce' | 'missedTwice';

export interface HabitStats {
  today: TodayState;
  rhythm: { state: RhythmState; pending: DateKey[]; lastMiss?: DateKey };
  totalReps: number;
  recent: { done: number; scheduled: number };
  recoveries: number;
  /** done = done days among the last `window` considered days; considered = how many considered days
   *  there were (fewer than `window` while the habit is young). */
  canAnchor: { ok: boolean; done: number; needed: number; window: number; considered: number };
  /** considered = how many considered days at the current level the window found (at most `window`). */
  upgrade: { eligible: boolean; done: number; window: number; daysOnLevel: number; considered: number };
  /** recent: newest first, at most 3, at the current level within the last 28 days (feel.recentFeels). */
  feel: { recent: Feel[]; signal?: 'light' | 'heavy' };
  /** Which Mức line and buttons apply (feel.levelAdvice). Never changes a level by itself. */
  advice: LevelAdvice | null;
}

/** SPEC §14.6 levelAdvice. `upgrade` keeps the v1 gate; 'light' only rewords the offer. */
export type LevelAdvice =
  | { kind: 'upgrade'; reason: 'steady' | 'light'; done: number; window: number }
  | { kind: 'shrink' }
  | { kind: 'cue' };

/** One habit over one review week (review.weekHabit). Never shown as "n trong 7". */
export interface HabitWeek {
  state: 'counted' | 'noSchedule' | 'paused';
  done: number; // scheduled done days in range (today only when done)
  considered: number; // done + missed + implicitMiss
  unconfirmed: number;
  skipped: number; // scheduled days in range logged as a rest day, today included
  recoveries: number; // done days in range whose previous considered day was a miss
}

export interface WeekHabitRow {
  habit: Habit;
  week: HabitWeek;
  rhythm: HabitStats['rhythm']['state']; // current state, not the week's
  advice: LevelAdvice | null; // current advice
}

/** Everything R1 shows in full mode (review.weekSummary). Only computed for the current review week. */
export interface WeekSummary {
  week: DateKey;
  from: DateKey;
  to: DateKey;
  includesToday: boolean;
  lastNext?: string; // weeklyReviews[week − 7]?.next
  pending: { habitId: Id; date: DateKey }[]; // pendingConfirmations within [from, to]
  identities: {
    identity: Identity;
    total: number; // votes(), cumulative
    added: number; // = strokes.length
    strokes: VoteStroke[]; // this week's strokes only
    habits: WeekHabitRow[]; // habitsInDayOrder
  }[];
  plans: {
    plan: BreakPlan;
    entry: ScorecardEntry;
    avoided: number;
    notes: string[]; // non-empty slip cue notes in range, newest first, at most REVIEW_NOTES_MAX
    logged: boolean; // some event (avoided or slip) dated in range; never a count
    reviewDue: boolean;
    checkDue: boolean;
  }[];
  rerunDue: boolean;
  lastRun?: ScorecardRun;
}

export interface RunDiffRow {
  id: Id;
  label: string;
  previousLabel?: string; // set when the paired labels differ after normalizeVi (a rename)
  from: Rating | null;
  to: Rating | null;
  plan?: 'live' | 'ended';
}

/** S3 (scorecardRuns.scorecardDiff). Never a before/after total: `after` shows only when `first`. */
export interface RunDiff {
  first: boolean; // no previous run
  changed: RunDiffRow[]; // paired, rating differs; next's day order
  added: RunDiffRow[]; // from: null; next's order
  gone: RunDiffRow[]; // to: null; prev's order
  unchanged: number;
  after: RatingCounts; // shown only when first
  habitsAdded: { id: Id; text: string }[];
  habitsRetired: { id: Id; text: string }[];
  plansStarted: { id: Id; label: string }[];
}

export interface CalendarCell {
  date: DateKey;
  /** For a date with a check-in, the check-in's status (also on today and on unscheduled bonus days).
   *  Otherwise dayStatus(); dates after today are 'notCounted'. */
  status: DayStatus;
  size?: DoneSize;
  skipReason?: SkipReason;
  isToday: boolean;
  isFuture: boolean;
  loggable: boolean; // isLoggable(date, today, backfillDays)
  paused: boolean; // inside a pause, an away stretch included (SPEC §4 T1 "Away")
}

export type AnchorIssue =
  | { code: 'frequencyGap'; days: Weekday[] }
  | { code: 'anchorPaused' }
  | { code: 'locationDiffers'; anchorLocation: string };

export type CandidateReason =
  | 'daily' // anchor happens all 7 days
  | 'sameLocation'
  | 'naturalPair'
  | 'event'
  | 'ratedPlus'
  | 'oftenRushed'
  | 'ratedMinus'
  | 'vague'
  | 'frequencyGap' // bucket needsOverride
  | 'notConsistent' // bucket unavailable (habit anchors)
  | 'sleep' // bucket unavailable (sleep bookend)
  | 'breakPlan'; // bucket unavailable (entry with a live break plan)

export interface Candidate {
  ref: AnchorRef;
  /** Entry label, or the habit's current two-minute text. */
  label: string;
  kind: 'action' | 'event' | 'habit';
  /** The anchor's own time: entry.timeMin, or effectiveTime(habit). */
  timeMin?: Minute;
  location?: string;
  /** Entry schedule, or the habit's schedule today. */
  schedule: Schedule;
  score: number;
  reasons: CandidateReason[];
  /** Days of the draft's schedule that the anchor does not cover. */
  gap: Weekday[];
  /** Habit anchors only: consistency numbers from canAnchor, for "mới làm {done} trong {window} lần
   *  gần nhất (cần {needed})". `window` is how many recent scheduled times `done` is counted over: the
   *  anchor threshold window, or fewer while the habit has not had that many yet (`full` false: a young
   *  habit, not an inconsistent one). */
  consistency?: { done: number; needed: number; window: number; full: boolean };
}

export type DraftMissing = 'identity' | 'behavior' | 'twoMinute' | 'anchor' | 'location';

export type DraftWarning =
  | { code: 'outcome' }
  | { code: 'exceedsTwoMinutes' }
  | { code: 'vagueAnchor'; label: string }
  | { code: 'frequencyGap'; days: Weekday[]; anchorSchedule: Schedule }
  | { code: 'chaining'; anchorLabel: string; tail: Habit }
  | { code: 'rewardConflict' };

export interface RatingCounts {
  plus: number;
  minus: number;
  neutral: number;
  unrated: number;
}

export type TallySize = 'strip' | 'block' | 'field';
export interface TallyLayout {
  side: number;
  pitch: number;
  groupsPerRow: number;
  rows: number;
  visible: number;
  hidden: number;
}
export interface VoteStroke {
  key: CheckInKey;
  date: DateKey;
}
/** Any stroke the Tally can draw: a vote (key = CheckInKey) or an avoidance (key = `${planId}|${at}`). */
export interface TallyStroke {
  key: string;
  date: DateKey;
}

export type PlanLine =
  | { kind: 'check' }
  | { kind: 'task'; lever: PlanTaskLever; task: PlanTask }
  | { kind: 'review' }
  | null;
export interface PlanRow {
  planId: Id;
  total: number; // avoided events, all time
  today: number; // avoided events today
  recent: number; // avoided events in the last 28 days
  strokes: TallyStroke[]; // the same 28 days, chronological
  line: PlanLine;
}

export interface IdentitySummary {
  identity: Identity;
  /** Non-retired habits for this identity, in timeline order. */
  habits: Habit[];
  total: number;
  p7: number;
  p30: number;
}

export type TimelineItem =
  | {
      kind: 'entry';
      entry: ScorecardEntry;
      scheduledToday: boolean;
      prepLines: { habitId: Id; text: string }[];
      gapBeforePx: number;
      /** Present iff the entry has a live break plan (SPEC §13.5). */
      plan?: PlanRow;
    }
  | {
      kind: 'habit';
      habit: Habit;
      anchorLabel: string;
      anchorKind: 'action' | 'event' | 'habit';
      chained: boolean;
      timeMin?: Minute;
      stats: HabitStats;
      isNew: boolean;
      bundle?: { text: string; unlocked: boolean };
      issues: AnchorIssue[];
    }
  | { kind: 'now'; nowMin: Minute }
  | { kind: 'gap'; minutes: number }
  | { kind: 'collapsed'; entryIds: Id[] }
  | { kind: 'sleep'; minutes: number }
  /** Each with its stats from the same habitStatsFor as the habit items, so no row reads the
   *  check-ins again. */
  | { kind: 'orphans'; habits: { habit: Habit; stats: HabitStats }[] };
