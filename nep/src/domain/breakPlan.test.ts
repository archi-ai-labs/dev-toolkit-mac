import { describe, expect, it } from 'vitest';
import {
  afterReview,
  anchorAbove,
  avoidStrokes,
  avoidedBetween,
  avoidedOn,
  avoidedTotal,
  canStartPlan,
  cueEntry,
  isLive,
  latestPlanFor,
  latestSlip,
  livePlanFor,
  livePlansByEntry,
  looksRecurring,
  pendingTasks,
  planLine,
  planRecoveries,
  planRow,
  planTopic,
  precedingEntry,
  replacementAnchor,
  replacementNeed,
  reviewDue,
  ROW_WINDOW_DAYS,
  SLIP_CHECK_FRESH_DAYS,
  SLIP_WALK_DAYS,
  slipCheckDue,
  slipOn,
  slipRun,
  slipRunNotes,
  usedLevers,
} from './breakPlan';
import { migrate } from './migrations';
import { entryScheduledOn } from './schedule';
import { makeDemoData } from './seed';
import { NOW_ISO, TODAY, back, entryIn, entryRef, hm, idGen, makeData, makeEntry, sleep, wake } from './testFactories';
import { addDays, diffDays, weekdayOf } from './time';
import type { AppData, BreakPlan, DateKey, Id, PlanEvent, PlanTask, Schedule, ScorecardEntry, Weekday } from './types';

// TODAY (2026-10-22) is a Thursday: back(3) is Monday 19, back(6) Friday 16.

const pad = (n: number) => String(n).padStart(2, '0');

/** An avoided event on `date`; `n` orders events within a day. */
const avoided = (date: DateKey, n = 0): PlanEvent => ({ date, at: `${date}T02:${pad(n)}:00.000Z`, type: 'avoided' });
const slip = (date: DateKey, cueNote?: string): PlanEvent => ({
  date,
  at: `${date}T12:00:00.000Z`,
  type: 'slip',
  ...(cueNote === undefined ? {} : { cueNote }),
});
const sorted = (events: PlanEvent[]) =>
  [...events].sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.at < b.at ? -1 : a.at > b.at ? 1 : 0));

const task = (id: Id, text: string, doneAt?: string): PlanTask => ({
  id,
  text,
  createdAt: NOW_ISO,
  ...(doneAt === undefined ? {} : { doneAt }),
});

function makePlan(over: Partial<BreakPlan> & { id: Id; entryId: Id }): BreakPlan {
  const startDate = over.startDate ?? back(10);
  const ended = over.status === 'ended';
  return {
    cue: { feelings: [] },
    invisible: [task(`${over.id}-t1`, 'Chuyển cục sạc ra khỏi phòng ngủ', NOW_ISO)],
    difficult: [],
    events: [],
    reviews: [],
    startDate,
    status: 'active',
    ...(ended ? { endedAt: NOW_ISO } : { reviewOn: addDays(startDate, 7) }),
    createdAt: NOW_ISO,
    updatedAt: NOW_ISO,
    ...over,
    ...(over.events ? { events: sorted(over.events) } : {}),
  };
}

const withPlans = (data: AppData, ...plans: BreakPlan[]): AppData => ({
  ...data,
  breakPlans: { ...data.breakPlans, ...Object.fromEntries(plans.map((p) => [p.id, p])) },
});

/** wake 06:30 (event), e1 06:32 Lướt điện thoại (−), e2 06:50 Đánh răng (+), e3 07:00 Xem YouTube (−), sleep. */
const day = () =>
  makeData({
    entries: [
      wake({ label: 'Chuông báo thức reo', kind: 'event', location: 'phòng ngủ', rating: '=' }),
      makeEntry({ id: 'e1', order: 2000, label: 'Lướt điện thoại trên giường', timeMin: hm(6, 32), rating: '-' }),
      makeEntry({ id: 'e2', order: 3000, label: 'Đánh răng', timeMin: hm(6, 50), rating: '+' }),
      makeEntry({ id: 'e3', order: 4000, label: 'Xem YouTube trên sofa', timeMin: hm(7), rating: '-' }),
      sleep({ rating: '-' }),
    ],
  });

const withEntry = (data: AppData, e: ScorecardEntry): AppData => ({ ...data, entries: { ...data.entries, [e.id]: e } });

const daily = makeEntry({ id: 'x', schedule: { kind: 'daily' } });
const weekdays = makeEntry({ id: 'x', schedule: { kind: 'weekdays' } });

describe('isLive, livePlanFor, latestPlanFor', () => {
  it('picks the live plan, newest createdAt when repair missed a duplicate', () => {
    const old = makePlan({ id: 'p-old', entryId: 'e1', createdAt: '2026-10-01T00:00:00.000Z' });
    const neu = makePlan({ id: 'p-new', entryId: 'e1', createdAt: '2026-10-05T00:00:00.000Z' });
    const ended = makePlan({ id: 'p-end', entryId: 'e1', status: 'ended', createdAt: '2026-10-09T00:00:00.000Z' });
    const data = withPlans(day(), old, neu, ended);
    expect(isLive(neu)).toBe(true);
    expect(isLive(ended)).toBe(false);
    expect(livePlanFor(data, 'e1')?.id).toBe('p-new');
    expect(latestPlanFor(data, 'e1')?.id).toBe('p-end');
    expect(livePlanFor(data, 'e3')).toBeUndefined();
    expect(latestPlanFor(data, 'e3')).toBeUndefined();
  });

  it('an ended plan is history, not a live plan', () => {
    const data = withPlans(day(), makePlan({ id: 'p', entryId: 'e1', status: 'ended' }));
    expect(livePlanFor(data, 'e1')).toBeUndefined();
    expect(latestPlanFor(data, 'e1')?.id).toBe('p');
  });
});

describe('canStartPlan', () => {
  it('ok on a rated − entry without a live plan', () => {
    expect(canStartPlan(day(), 'e1')).toEqual({ ok: true });
  });

  it('notFound for an unknown or archived entry', () => {
    expect(canStartPlan(day(), 'missing')).toEqual({ ok: false, reason: 'notFound' });
    const archived = withEntry(day(), { ...entryIn(day(), 'e1'), archivedAt: NOW_ISO });
    expect(canStartPlan(archived, 'e1')).toEqual({ ok: false, reason: 'notFound' });
  });

  it('bookend for wake and sleep, whatever the rating', () => {
    expect(canStartPlan(day(), 'sleep')).toEqual({ ok: false, reason: 'bookend' });
    const minusWake = withEntry(day(), wake({ rating: '-' }));
    expect(canStartPlan(minusWake, 'wake')).toEqual({ ok: false, reason: 'bookend' });
  });

  it('notMinus for +, = and unrated entries', () => {
    expect(canStartPlan(day(), 'e2')).toEqual({ ok: false, reason: 'notMinus' });
    const neutral = withEntry(day(), { ...entryIn(day(), 'e2'), rating: '=' });
    expect(canStartPlan(neutral, 'e2')).toEqual({ ok: false, reason: 'notMinus' });
    const unrated = withEntry(day(), { ...entryIn(day(), 'e2'), rating: null });
    expect(canStartPlan(unrated, 'e2')).toEqual({ ok: false, reason: 'notMinus' });
  });

  it('hasPlan with the live plan id; an ended plan does not block a new one', () => {
    const live = withPlans(day(), makePlan({ id: 'p', entryId: 'e1' }));
    expect(canStartPlan(live, 'e1')).toEqual({ ok: false, reason: 'hasPlan', planId: 'p' });
    const ended = withPlans(day(), makePlan({ id: 'p', entryId: 'e1', status: 'ended' }));
    expect(canStartPlan(ended, 'e1')).toEqual({ ok: true });
  });

  it('hasPlan still wins after the entry is re-rated, so the wizard guard leads to the plan', () => {
    const data = withEntry(withPlans(day(), makePlan({ id: 'p', entryId: 'e1' })), { ...entryIn(day(), 'e1'), rating: '=' });
    expect(canStartPlan(data, 'e1')).toEqual({ ok: false, reason: 'hasPlan', planId: 'p' });
  });
});

describe('precedingEntry', () => {
  it('undefined for the first entry, the wake entry for the one after it', () => {
    expect(precedingEntry(day(), 'wake')).toBeUndefined();
    expect(precedingEntry(day(), 'e1')?.id).toBe('wake');
    expect(precedingEntry(day(), 'e3')?.id).toBe('e2');
  });

  it('skips archived entries and resolves for an archived entry by its order', () => {
    const archived = withEntry(day(), { ...entryIn(day(), 'e2'), archivedAt: NOW_ISO });
    expect(precedingEntry(archived, 'e3')?.id).toBe('e1');
    expect(precedingEntry(archived, 'e2')?.id).toBe('e1');
    expect(precedingEntry(day(), 'missing')).toBeUndefined();
  });
});

describe('cueEntry', () => {
  const plan = makePlan({ id: 'p', entryId: 'e3', cue: { precedingEntryId: 'e1', feelings: [] } });

  it('keeps the stored cue while it is active and earlier', () => {
    expect(cueEntry(day(), plan)?.id).toBe('e1');
  });

  it('falls back to the preceding entry after the cue is archived', () => {
    const data = withEntry(day(), { ...entryIn(day(), 'e1'), archivedAt: NOW_ISO });
    expect(cueEntry(data, plan)?.id).toBe('e2');
  });

  it('falls back after a move puts the cue below the plan entry', () => {
    const data = withEntry(day(), { ...entryIn(day(), 'e1'), order: 5000 });
    expect(cueEntry(data, plan)?.id).toBe('e2');
  });

  it('uses the preceding entry when no cue was stored, or the cue is unknown', () => {
    expect(cueEntry(day(), makePlan({ id: 'q', entryId: 'e3' }))?.id).toBe('e2');
    expect(cueEntry(day(), makePlan({ id: 'q', entryId: 'e3', cue: { precedingEntryId: 'gone', feelings: [] } }))?.id).toBe('e2');
  });
});

describe('anchorAbove and replacementAnchor', () => {
  it('starts at the preferred cue when it is earlier, else at the preceding entry', () => {
    expect(anchorAbove(day(), 'e3', 'e1')).toEqual(entryRef('e1'));
    expect(anchorAbove(day(), 'e3')).toEqual(entryRef('e2'));
    // A preferred id that is not earlier (or unknown) is ignored.
    expect(anchorAbove(day(), 'e1', 'e3')).toEqual(entryRef('wake'));
    expect(anchorAbove(day(), 'e1', 'gone')).toEqual(entryRef('wake'));
  });

  it('walks upward past entries with a live plan', () => {
    const data = withPlans(day(), makePlan({ id: 'p1', entryId: 'e1' }), makePlan({ id: 'p3', entryId: 'e3' }));
    // From e3 with cue e1 (live plan): e1 is skipped, wake is next.
    expect(replacementAnchor(data, makePlan({ id: 'p3', entryId: 'e3', cue: { precedingEntryId: 'e1', feelings: [] } }))).toEqual(
      entryRef('wake'),
    );
    const onE2 = withPlans(day(), makePlan({ id: 'p2', entryId: 'e2' }));
    expect(anchorAbove(onE2, 'e3')).toEqual(entryRef('e1'));
  });

  it('never returns the sleep bookend', () => {
    // A corrupted order puts an entry after sleep: the walk passes sleep.
    const data = withEntry(day(), makeEntry({ id: 'late', order: 2_000_000, rating: '-' }));
    expect(anchorAbove(data, 'late')).toEqual(entryRef('e3'));
    expect(anchorAbove(data, 'late', 'sleep')).toEqual(entryRef('e3'));
  });

  it('undefined at the top, or when everything above has a live plan', () => {
    expect(anchorAbove(day(), 'wake')).toBeUndefined();
    const data = withPlans(
      makeData({ entries: [makeEntry({ id: 'a', order: 2000, rating: '-' }), makeEntry({ id: 'b', order: 3000, rating: '-' }), sleep()] }),
      makePlan({ id: 'pa', entryId: 'a' }),
    );
    expect(anchorAbove(data, 'b')).toBeUndefined();
    expect(anchorAbove(day(), 'missing')).toBeUndefined();
  });

  it('replacementAnchor uses the stored cue as the preferred start', () => {
    const plan = makePlan({ id: 'p', entryId: 'e3', cue: { precedingEntryId: 'wake', feelings: [] } });
    expect(replacementAnchor(day(), plan)).toEqual(entryRef('wake'));
  });
});

describe('avoidance counts and strokes', () => {
  const plan = makePlan({
    id: 'p',
    entryId: 'e1',
    events: [avoided(back(29)), avoided(back(28)), avoided(back(27)), avoided(TODAY, 2), avoided(TODAY, 1), slip(back(1))],
  });

  it('counts avoided events only', () => {
    expect(avoidedTotal(plan)).toBe(5);
    expect(avoidedOn(plan, TODAY)).toBe(2);
    expect(avoidedOn(plan, back(1))).toBe(0);
    expect(avoidedBetween(plan, undefined, TODAY)).toBe(5);
    expect(avoidedBetween(plan, back(28), TODAY)).toBe(3);
    expect(avoidedBetween(plan, back(28), back(1))).toBe(1);
  });

  it('avoidedBetween from a review counts what was logged after it, or after its day without a time', () => {
    // TODAY's two avoidances are at 02:01 and 02:02.
    expect(avoidedBetween(plan, { on: TODAY, at: `${TODAY}T02:01:30.000Z` }, TODAY)).toBe(1);
    expect(avoidedBetween(plan, { on: TODAY }, TODAY)).toBe(0);
    expect(avoidedBetween(plan, { on: back(28) }, TODAY)).toBe(3);
    expect(avoidedBetween(plan, undefined, TODAY)).toBe(5);
  });

  it('afterReview: every event without a review; after `at` when set, else after `on`', () => {
    const early = avoided(TODAY, 1);
    const late = { ...avoided(TODAY, 2), at: `${TODAY}T09:00:00.000Z` };
    const before = slip(back(1));
    expect([early, late, before].map(afterReview(undefined))).toEqual([true, true, true]);
    expect([early, late, before].map(afterReview({ on: TODAY, at: `${TODAY}T05:00:00.000Z` }))).toEqual([false, true, false]);
    expect([early, late, before].map(afterReview({ on: TODAY }))).toEqual([false, false, false]);
    expect([early, late, before].map(afterReview({ on: back(2) }))).toEqual([true, true, true]);
  });

  it('slipOn finds the day’s slip', () => {
    expect(slipOn(plan, back(1))?.type).toBe('slip');
    expect(slipOn(plan, TODAY)).toBeUndefined();
  });

  it('avoidStrokes keeps (today − window, today]: 27 days back is in, 28 and 29 are out', () => {
    const strokes = avoidStrokes(plan, TODAY, ROW_WINDOW_DAYS);
    expect(strokes.map((s) => s.date)).toEqual([back(27), TODAY, TODAY]);
    expect(avoidStrokes(plan, TODAY, 29).map((s) => s.date)).toEqual([back(28), back(27), TODAY, TODAY]);
  });

  it('avoidStrokes are chronological by (date, at) with plan|at keys', () => {
    const unsorted: BreakPlan = { ...plan, events: [avoided(TODAY, 2), avoided(back(27)), avoided(TODAY, 1)] };
    expect(avoidStrokes(unsorted, TODAY, ROW_WINDOW_DAYS)).toEqual([
      { key: `p|${back(27)}T02:00:00.000Z`, date: back(27) },
      { key: `p|${TODAY}T02:01:00.000Z`, date: TODAY },
      { key: `p|${TODAY}T02:02:00.000Z`, date: TODAY },
    ]);
  });

  it('avoidStrokes keys stay unique when two events share a timestamp', () => {
    const twin: BreakPlan = { ...plan, events: [avoided(TODAY), avoided(TODAY)] };
    const keys = avoidStrokes(twin, TODAY, ROW_WINDOW_DAYS).map((s) => s.key);
    expect(new Set(keys).size).toBe(2);
    expect(keys[0]).toBe(`p|${TODAY}T02:00:00.000Z`);
  });

  it('ignores events after today', () => {
    expect(avoidStrokes(plan, back(1), ROW_WINDOW_DAYS).map((s) => s.date)).toEqual([back(28), back(27)]);
  });
});

describe('slipRun', () => {
  const run = (events: PlanEvent[], entry: ScorecardEntry | undefined = daily, today = TODAY) =>
    slipRun(makePlan({ id: 'p', entryId: 'x', events }), entry, today);

  it('daily entry: slip, slip -> 2', () => {
    expect(run([slip(back(1)), slip(TODAY)])).toBe(2);
    expect(run([slip(back(2)), slip(back(1))])).toBe(2);
  });

  it('daily entry: slip, avoided, slip -> 1', () => {
    expect(run([slip(back(2)), avoided(back(1)), slip(TODAY)])).toBe(1);
  });

  it('daily entry: slip, quiet ×3, slip -> 1', () => {
    expect(run([slip(back(4)), slip(TODAY)])).toBe(1);
  });

  it('a day with a slip and 3 avoidances counts as a slip', () => {
    expect(run([slip(back(1)), avoided(TODAY, 1), avoided(TODAY, 2), avoided(TODAY, 3), slip(TODAY)])).toBe(2);
  });

  it('ignores future events', () => {
    const events = [slip(back(1)), slip(TODAY)];
    expect(run(events, daily, back(1))).toBe(1);
    expect(run(events, daily, back(2))).toBe(0);
    expect(latestSlip(makePlan({ id: 'p', entryId: 'x', events }), back(1))).toBe(back(1));
  });

  it('no slip -> 0', () => {
    expect(run([avoided(TODAY)])).toBe(0);
  });

  it('weekdays entry: slip Fri, slip Mon -> 2', () => {
    expect(weekdayOf(back(6))).toBe(5);
    expect(weekdayOf(back(3))).toBe(1);
    expect(run([slip(back(6)), slip(back(3))], weekdays)).toBe(2);
    // Thursday before the Friday is scheduled and empty: the run stops there.
    expect(run([slip(back(7)), slip(back(6)), slip(back(3))], weekdays)).toBe(3);
    expect(run([slip(back(8)), slip(back(6)), slip(back(3))], weekdays)).toBe(2);
  });

  it('a slip logged on an unscheduled day counts', () => {
    // Saturday back(5) is not a weekday; Friday back(6) is scheduled and empty.
    expect(run([slip(back(5)), slip(back(3))], weekdays)).toBe(2);
  });

  it('an avoidance logged on an unscheduled day breaks the run, as planRecoveries counts it', () => {
    // Friday slip, Saturday avoided, Monday slip: the Saturday is the day after the Friday slip.
    const events = [slip(back(6)), avoided(back(5)), slip(back(3))];
    expect(run(events, weekdays)).toBe(1);
    expect(planRecoveries(makePlan({ id: 'p', entryId: 'x', events }), weekdays, TODAY)).toBe(1);
    // A quiet weekend still skips.
    expect(run([slip(back(6)), slip(back(3))], weekdays)).toBe(2);
  });

  it('an undefined entry counts every day as scheduled', () => {
    expect(run([slip(back(6)), slip(back(3))], undefined)).toBe(1);
    expect(run([slip(back(4)), slip(back(3))], undefined)).toBe(2);
  });

  it('the walk stops after 14 days', () => {
    // Scheduled on Thursdays only: slips on three Thursdays, the oldest 14 days before the latest.
    const thursdays = makeEntry({ id: 'x', schedule: { kind: 'custom', days: [weekdayOf(TODAY)] } });
    expect(run([slip(back(14)), slip(back(7)), slip(TODAY)], thursdays)).toBe(2);
    // 13 days back is still inside the walk (an unscheduled Friday).
    expect(run([slip(back(13)), slip(back(7)), slip(TODAY)], thursdays)).toBe(3);
  });
});

describe('slipRunNotes', () => {
  it('non-empty notes of the counted slips, newest first', () => {
    const plan = makePlan({
      id: 'p',
      entryId: 'x',
      events: [slip(back(5), 'không tính'), avoided(back(4)), slip(back(3), 'vừa ăn tối xong'), slip(back(2), '  '), slip(back(1), 'mệt sau giờ làm')],
    });
    expect(slipRunNotes(plan, daily, TODAY)).toEqual(['mệt sau giờ làm', 'vừa ăn tối xong']);
    // On back(2) the newest slip has a blank note; the one before it still counts.
    expect(slipRunNotes(plan, daily, back(2))).toEqual(['vừa ăn tối xong']);
    expect(slipRunNotes(plan, daily, back(6))).toEqual([]);
  });

  it('stops at an avoidance on an unscheduled day', () => {
    const events = [slip(back(6), 'vừa ăn tối xong'), avoided(back(5)), slip(back(3), 'mệt')];
    const plan = makePlan({ id: 'p', entryId: 'x', events });
    expect(slipRunNotes(plan, weekdays, TODAY)).toEqual(['mệt']);
  });
});

describe('slipCheckDue', () => {
  const due = (over: Partial<BreakPlan>, today = TODAY, entry: ScorecardEntry | undefined = daily) =>
    slipCheckDue(makePlan({ id: 'p', entryId: 'x', ...over }), entry, today);

  it('needs two slips in a row', () => {
    expect(due({ events: [slip(back(1)), slip(TODAY)] })).toBe(true);
    expect(due({ events: [slip(TODAY)] })).toBe(false);
    expect(due({ events: [slip(back(2)), avoided(back(1)), slip(TODAY)] })).toBe(false);
  });

  it('fresh for 7 days after the latest slip, not 8', () => {
    expect(due({ events: [slip(back(8)), slip(back(7))] })).toBe(true);
    expect(due({ events: [slip(back(9)), slip(back(8))] })).toBe(false);
  });

  it('cleared by an ack on the latest slip day, shown again after a new slip', () => {
    const events = [slip(back(2)), slip(back(1))];
    expect(due({ events, slipCheckAckOn: back(1) })).toBe(false);
    expect(due({ events, slipCheckAckOn: TODAY })).toBe(false);
    expect(due({ events, slipCheckAckOn: back(2) })).toBe(true);
    expect(due({ events: [...events, slip(TODAY)], slipCheckAckOn: back(1) })).toBe(true);
  });

  it('false when the plan has ended', () => {
    expect(due({ events: [slip(back(1)), slip(TODAY)], status: 'ended', endedAt: NOW_ISO })).toBe(false);
  });

  it('slips on two days with an avoidance between them do not open the check, even on an unscheduled day', () => {
    expect(due({ events: [slip(back(6)), avoided(back(5)), slip(back(3))] }, TODAY, weekdays)).toBe(false);
    expect(due({ events: [slip(back(6)), slip(back(3))] }, TODAY, weekdays)).toBe(true);
  });
});

describe('planRecoveries', () => {
  const rec = (events: PlanEvent[], entry: ScorecardEntry | undefined = daily, today = TODAY) =>
    planRecoveries(makePlan({ id: 'p', entryId: 'x', events }), entry, today);

  it('slip then avoided on the next scheduled day -> 1', () => {
    expect(rec([slip(back(2)), avoided(back(1))])).toBe(1);
  });

  it('slip, quiet day, avoided -> 0', () => {
    expect(rec([slip(back(3)), avoided(back(1))])).toBe(0);
  });

  it('the next day must hold an avoidance and no slip', () => {
    expect(rec([slip(back(2)), avoided(back(1)), slip(back(1))])).toBe(0);
    expect(rec([slip(TODAY)])).toBe(0);
  });

  it('skips unscheduled quiet days, but an event on one makes it the next day', () => {
    // Friday slip, Monday avoided: the weekend is not scheduled and quiet.
    expect(rec([slip(back(6)), avoided(back(3))], weekdays)).toBe(1);
    // Friday slip, Saturday avoided (an event on an unscheduled day).
    expect(rec([slip(back(6)), avoided(back(5))], weekdays)).toBe(1);
  });

  it('ignores days after today', () => {
    expect(rec([slip(back(2)), avoided(back(1))], daily, back(2))).toBe(0);
  });

  it('counts each slip day once', () => {
    expect(rec([slip(back(5)), avoided(back(4)), slip(back(2)), avoided(back(1))])).toBe(2);
  });
});

describe('reviewDue', () => {
  const start = back(7);
  const plan = makePlan({ id: 'p', entryId: 'e1', startDate: start });

  it('false at start+6, true at start+7 and after', () => {
    expect(reviewDue(plan, addDays(start, 6))).toBe(false);
    expect(reviewDue(plan, addDays(start, 7))).toBe(true);
    expect(reviewDue(plan, addDays(start, 30))).toBe(true);
  });

  it('false when ended', () => {
    expect(reviewDue(makePlan({ id: 'p', entryId: 'e1', startDate: start, status: 'ended' }), TODAY)).toBe(false);
  });
});

describe('pendingTasks and usedLevers', () => {
  const plan = makePlan({
    id: 'p',
    entryId: 'e1',
    invisible: [task('h1', 'Chuyển cục sạc', NOW_ISO), task('h2', 'Gỡ app')],
    difficult: [task('b1', 'Đăng xuất'), task('b2', 'Hẹn giờ tắt wifi', NOW_ISO)],
  });

  it('pendingTasks: undone tasks, invisible order then difficult order', () => {
    expect(pendingTasks(plan).map((p) => [p.lever, p.task.id])).toEqual([
      ['hide', 'h2'],
      ['block', 'b1'],
    ]);
  });

  it('usedLevers: law order; lists by length, attract and contract by any text', () => {
    expect(usedLevers(plan)).toEqual(['hide', 'block']);
    expect(usedLevers({ ...plan, invisible: [], unattractive: { reframe: '  ' }, unsatisfying: { consequence: 'rửa bát' } })).toEqual([
      'block',
      'contract',
    ]);
    expect(
      usedLevers({ ...plan, unattractive: { pointAndCall: 'Mình sắp lướt' }, unsatisfying: { partner: 'Lan' } }),
    ).toEqual(['hide', 'attract', 'block', 'contract']);
  });
});

describe('planLine', () => {
  const twoSlips = [slip(back(1)), slip(TODAY)];
  const pendingTask = [task('t', 'Tắt tự động phát tập tiếp theo')];
  const reviewNow = { startDate: back(7) };

  it('check > task > review', () => {
    const all = makePlan({ id: 'p', entryId: 'x', events: twoSlips, difficult: pendingTask, ...reviewNow });
    expect(planLine(all, daily, TODAY)).toEqual({ kind: 'check' });
    const noCheck = { ...all, events: [] };
    expect(planLine(noCheck, daily, TODAY)).toEqual({ kind: 'task', lever: 'block', task: pendingTask[0] });
    const noTask = { ...noCheck, difficult: [] };
    expect(planLine(noTask, daily, TODAY)).toEqual({ kind: 'review' });
  });

  it('null when nothing is due, and null when ended', () => {
    expect(planLine(makePlan({ id: 'p', entryId: 'x', startDate: back(2) }), daily, TODAY)).toBeNull();
    const ended = makePlan({ id: 'p', entryId: 'x', events: twoSlips, difficult: pendingTask, status: 'ended' });
    expect(planLine(ended, daily, TODAY)).toBeNull();
  });
});

describe('planRow', () => {
  it('totals, today, the 28-day strokes and the line', () => {
    const plan = makePlan({
      id: 'p',
      entryId: 'e1',
      startDate: back(40),
      reviewOn: back(1),
      events: [avoided(back(35)), avoided(back(28)), avoided(back(27)), avoided(TODAY, 1), avoided(TODAY, 2)],
    });
    const row = planRow(withPlans(day(), plan), plan, TODAY);
    expect(row).toMatchObject({ planId: 'p', total: 5, today: 2, recent: 3, line: { kind: 'review' } });
    expect(row.strokes.map((s) => s.date)).toEqual([back(27), TODAY, TODAY]);
    expect(row.recent).toBe(row.strokes.length);
  });

  it('reads the entry schedule for the check', () => {
    // A weekdays entry: slips Friday and Monday are a run of two.
    const data = withEntry(day(), { ...entryIn(day(), 'e1'), schedule: { kind: 'weekdays' } });
    const plan = makePlan({ id: 'p', entryId: 'e1', startDate: back(6), events: [slip(back(6)), slip(back(3))] });
    expect(planRow(data, plan, TODAY).line).toEqual({ kind: 'check' });
    expect(planRow(day(), plan, TODAY).line).toBeNull();
  });
});

describe('demo plans (SPEC §13.8 P1, P2) hold their states', () => {
  // Both entries are daily in the seed.
  it('P1: review due, no check, one recovery, row line = review', () => {
    // 14 avoided over days −9..−1, none on −4; the slip on −4; avoided on −3.
    const days = [9, 9, 8, 8, 7, 7, 6, 6, 5, 5, 3, 2, 2, 1];
    const events = [...days.map((d, i) => avoided(back(d), i)), slip(back(4), 'vừa tắt báo thức')];
    const p1 = makePlan({
      id: 'P1',
      entryId: 'e1',
      startDate: back(9),
      cue: { precedingEntryId: 'wake', feelings: ['tired'] },
      need: 'rest',
      invisible: [task('i', 'Chuyển cục sạc ra khỏi phòng ngủ', `${back(8)}T01:00:00.000Z`)],
      difficult: [task('d', 'Đăng xuất mạng xã hội, không lưu mật khẩu', `${back(7)}T01:00:00.000Z`)],
      events,
    });
    const e = entryIn(day(), 'e1');
    expect(avoidedTotal(p1)).toBe(14);
    expect(reviewDue(p1, TODAY)).toBe(true);
    expect(slipCheckDue(p1, e, TODAY)).toBe(false);
    expect(planRecoveries(p1, e, TODAY)).toBe(1);
    expect(planLine(p1, e, TODAY)).toEqual({ kind: 'review' });
    expect(replacementNeed(p1)).toBe('rest');
  });

  it('P2: check due, no review, row line = check, both notes', () => {
    const p2 = makePlan({
      id: 'P2',
      entryId: 'e3',
      startDate: back(5),
      cue: { precedingEntryId: 'e2', feelings: [] },
      need: 'stress',
      invisible: [],
      difficult: [task('d', 'Tắt tự động phát tập tiếp theo')],
      unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' },
      events: [avoided(back(5)), avoided(back(4)), slip(back(2), 'vừa ăn tối xong'), slip(back(1), 'mệt sau giờ làm')],
    });
    const e = entryIn(day(), 'e3');
    expect(slipCheckDue(p2, e, TODAY)).toBe(true);
    expect(reviewDue(p2, TODAY)).toBe(false);
    expect(planLine(p2, e, TODAY)).toEqual({ kind: 'check' });
    expect(pendingTasks(p2).map((t) => t.task.text)).toEqual(['Tắt tự động phát tập tiếp theo']);
    expect(slipRunNotes(p2, e, TODAY)).toEqual(['mệt sau giờ làm', 'vừa ăn tối xong']);
    expect(usedLevers(p2)).toEqual(['block', 'contract']);
  });
});

describe('planTopic', () => {
  it.each([
    ['Lướt điện thoại trên giường', 'phone'],
    ['Lướt TikTok', 'phone'],
    ['Mở Facebook', 'phone'],
    ['Nhắn Zalo linh tinh', 'phone'],
    ['Xem Instagram', 'phone'],
    ['Xem reels', 'phone'],
    ['Đọc mạng xã hội', 'phone'],
    ['Xem YouTube trên sofa', 'video'],
    ['Xem phim đến khuya', 'video'],
    ['Cày Netflix', 'video'],
    ['Bật tivi', 'video'],
    ['Xem TV lúc ăn', 'video'],
    ['Chơi game', 'game'],
    ['Game trên máy tính', 'game'],
    ['Ăn đồ ngọt', 'sweets'],
    ['Ăn bánh ngọt buổi tối', 'sweets'],
    ['Ăn kẹo', 'sweets'],
    ['Ăn snack', 'sweets'],
    ['Ăn vặt', 'sweets'],
    ['Uống trà sữa', 'sweets'],
    ['Hút thuốc lá', 'smoking'],
    ['Hút thuốc sau bữa trưa', 'smoking'],
    ['Uống bia', 'drinking'],
    ['Uống rượu', 'drinking'],
    ['Đi nhậu', 'drinking'],
    ['Mua sắm online', 'shopping'],
    ['Lướt Shopee', 'phone'],
    ['Mở Shopee', 'shopping'],
    ['Xem Lazada', 'shopping'],
    ['Săn sale', 'shopping'],
    ['Mua online', 'shopping'],
  ])('%s -> %s', (label, topic) => {
    expect(planTopic(label)).toBe(topic);
  });

  it.each([
    ['Cãi nhau với con', 'other'],
    ['Gõ phím', 'other'],
    ['Kéo chăn ngủ tiếp', 'other'],
    ['Đá banh', 'other'],
    ['Đọc bìa sách', 'other'],
    ['nhau bia', 'drinking'],
    ['luot dien thoai', 'phone'],
    ['xem phim', 'video'],
    ['', 'other'],
  ])('accent rule and whole words: %s -> %s', (label, topic) => {
    expect(planTopic(label)).toBe(topic);
  });

  it('matches NFD input', () => {
    expect(planTopic('Lướt điện thoại trên giường'.normalize('NFD'))).toBe('phone');
  });
});

describe('looksRecurring', () => {
  it.each([
    ['Đăng xuất app sau mỗi lần dùng', true],
    ['Không mua đồ ngọt', true],
    ['Tránh mở tủ lạnh', true],
    ['Chỉ xem một tập', true],
    ['Tắt máy mỗi tối', true],
    ['Uống nước mỗi khi thèm', true],
    ['khong mua do ngot', true],
    ['dang xuat sau moi lan dung', true],
    ['Chuyển cục sạc ra khỏi phòng ngủ', false],
    ['Chi tiêu ít hơn', false],
    ['Gỡ app khỏi màn hình chính', false],
    ['Đặt sạc ở phòng khách, không mang vào', false],
  ])('%s -> %s', (text, expected) => {
    expect(looksRecurring(text)).toBe(expected);
  });
});

describe('replacementNeed (SPEC replacementChips)', () => {
  const plan = (over: Partial<BreakPlan>) => makePlan({ id: 'p', entryId: 'e1', ...over });

  it('by need', () => {
    expect(replacementNeed(plan({ need: 'stress' }))).toBe('stress');
    expect(replacementNeed(plan({ need: 'avoidance', cue: { feelings: ['tired'] } }))).toBe('avoidance');
  });

  it('from feelings when no need is set, first rule that applies', () => {
    expect(replacementNeed(plan({ cue: { feelings: ['bored', 'tired'] } }))).toBe('rest');
    expect(replacementNeed(plan({ cue: { feelings: ['anxious'] } }))).toBe('stress');
    expect(replacementNeed(plan({ cue: { feelings: ['stressed', 'lonely'] } }))).toBe('stress');
    expect(replacementNeed(plan({ cue: { feelings: ['lonely', 'bored'] } }))).toBe('connection');
    expect(replacementNeed(plan({ cue: { feelings: ['bored'] } }))).toBe('entertainment');
  });

  it('empty for other, and when no feeling names a need', () => {
    expect(replacementNeed(plan({ need: 'other', needNote: 'cho có việc', cue: { feelings: ['tired'] } }))).toBeUndefined();
    expect(replacementNeed(plan({ cue: { feelings: ['neutral'] } }))).toBeUndefined();
    expect(replacementNeed(plan({}))).toBeUndefined();
  });
});

describe('the events by day, against the walks over the event list they replaced', () => {
  it('give the same recoveries, slip runs and notes on random plans, events in any order', () => {
    for (let seed = 1; seed <= 400; seed++) {
      const { plan, entry, today } = randomPlan(seed);
      expectSameSlips(plan, entry, today, `seed ${seed}`);
    }
  });

  it('give the same answers on the plans of the sample documents and of the demo', () => {
    const docs: [string, AppData, DateKey[]][] = Object.entries(fixtures).map(([name, raw]) => [
      name,
      migrate(structuredClone(raw)),
      ['2026-09-10', '2026-10-15', '2026-10-21', '2026-11-30'],
    ]);
    for (const built of ['2026-03-09', '2026-10-22']) {
      docs.push([`demo of ${built}`, makeDemoData(built, idGen(), NOW_ISO), [built, addDays(built, 2), addDays(built, 20)]]);
    }
    let plans = 0;
    for (const [name, data, days] of docs) {
      for (const p of Object.values(data.breakPlans)) {
        plans++;
        for (const today of days) expectSameSlips(p, data.entries[p.entryId], today, `${name}, ${p.id} on ${today}`);
      }
    }
    expect(plans).toBeGreaterThan(3);
  });

  it('livePlansByEntry picks the plan livePlanFor picks for every entry', () => {
    for (let seed = 1; seed <= 200; seed++) {
      let s = seed;
      const r = () => {
        s = (s * 1664525 + 1013904223) >>> 0;
        return s / 2 ** 32;
      };
      const pick = <T,>(xs: readonly T[]): T => xs[Math.floor(r() * xs.length)] as T;
      // Few entries, createdAt values and statuses, so several plans share an entry and ties are common.
      const plans = Array.from({ length: Math.floor(r() * 8) }, (_, i) =>
        makePlan({
          id: `p${i}`,
          entryId: pick(['e1', 'e2', 'e3', 'gone']),
          createdAt: pick(['2026-10-01T00:00:00.000Z', '2026-10-02T00:00:00.000Z']),
          status: pick(['active', 'active', 'ended'] as const),
        }),
      );
      const data = withPlans(day(), ...plans);
      const index = livePlansByEntry(data);
      for (const entryId of ['e1', 'e2', 'e3', 'gone', 'wake']) {
        expect(index.get(entryId), `seed ${seed}, ${entryId}`).toBe(livePlanFor(data, entryId));
      }
    }
  });

  it('count recoveries over 40,000 events in well under a second', () => {
    const plan = (days: number) => {
      const events: PlanEvent[] = [];
      for (let i = days; i >= 1; i--) events.push(slip(back(i)), avoided(back(i)));
      return { ...makePlan({ id: 'p', entryId: 'x' }), events };
    };
    const small = plan(2000);
    expect(planRecoveries(small, daily, TODAY)).toBe(oldPlanRecoveries(small, daily, TODAY));
    const big = plan(20_000);
    const started = performance.now();
    const n = planRecoveries(big, daily, TODAY);
    // The walk over the event list took about 8 s: every slip day scanned every event.
    expect(performance.now() - started).toBeLessThan(500);
    // Each next day holds a slip as well as an avoidance, so none counts.
    expect(n).toBe(0);
  });
});

const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });

function expectSameSlips(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey, label: string): void {
  expect(planRecoveries(plan, entry, today), label).toBe(oldPlanRecoveries(plan, entry, today));
  const run = oldRunSlips(plan, entry, today);
  expect(slipRun(plan, entry, today), label).toBe(run.length);
  expect(slipRunNotes(plan, entry, today), label).toEqual(run.map((ev) => ev.cueNote?.trim() ?? '').filter((n) => n !== ''));
  expect(slipCheckDue(plan, entry, today), label).toBe(
    isLive(plan) &&
      latestSlip(plan, today) !== undefined &&
      !(plan.slipCheckAckOn !== undefined && plan.slipCheckAckOn >= (latestSlip(plan, today) as DateKey)) &&
      diffDays(today, latestSlip(plan, today) as DateKey) <= SLIP_CHECK_FRESH_DAYS &&
      run.length >= 2,
  );
}

/** A plan from a seeded LCG around a today near a DST change: slips (each with its own note, so the
 *  first slip of a day is told apart from the others) and avoidances on random days up to a few days
 *  past today, several on a day, in no order; an entry that is daily, on weekdays, on weekends, on one
 *  day a week, or missing. */
function randomPlan(seed: number): { plan: BreakPlan; entry: ScorecardEntry | undefined; today: DateKey } {
  let s = seed >>> 0;
  const r = () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
  const int = (lo: number, hi: number) => lo + Math.floor(r() * (hi - lo + 1));
  const pick = <T,>(xs: readonly T[]): T => xs[Math.floor(r() * xs.length)] as T;
  const today = pick([addDays('2026-03-08', int(-15, 15)), addDays('2026-11-01', int(-15, 15)), addDays(TODAY, int(-30, 30))]);
  const span = pick([5, 14, 40]);
  const events: PlanEvent[] = Array.from({ length: int(0, 30) }, (_, i) => {
    const date = addDays(today, int(-span, 3));
    return r() < 0.45
      ? { date, at: `${date}T12:${pad(i % 60)}:00.000Z`, type: 'slip', ...(r() < 0.7 ? { cueNote: ` ghi chú ${i} ` } : {}) }
      : { date, at: `${date}T02:${pad(i % 60)}:00.000Z`, type: 'avoided' };
  });
  const schedule = pick<Schedule>([
    { kind: 'daily' },
    { kind: 'weekdays' },
    { kind: 'weekends' },
    { kind: 'custom', days: [int(0, 6) as Weekday] },
  ]);
  const entry = r() < 0.15 ? undefined : makeEntry({ id: 'x', schedule });
  const acked = r() < 0.2 ? { slipCheckAckOn: addDays(today, int(-5, 0)) } : {};
  const status = r() < 0.1 ? ('ended' as const) : ('active' as const);
  return { plan: { ...makePlan({ id: 'p', entryId: 'x', status, ...acked }), events }, entry, today };
}

// ---------- the walks over the event list that eventsByDay replaced ----------
// Kept here only, as the reference the map lookups must match.

const OLD_MAX_WALK = 3660;
const oldScheduledOn = (entry: ScorecardEntry | undefined, d: DateKey) => entry === undefined || entryScheduledOn(entry, d);

function oldRunSlips(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): PlanEvent[] {
  const last = latestSlip(plan, today);
  if (last === undefined) return [];
  const eventDays = new Set(plan.events.map((ev) => ev.date));
  const out: PlanEvent[] = [];
  for (let i = 0; i < SLIP_WALK_DAYS; i++) {
    const d = addDays(last, -i);
    const found = slipOn(plan, d);
    if (found) out.push(found);
    else if (oldScheduledOn(entry, d) || eventDays.has(d)) break;
  }
  return out;
}

function oldPlanRecoveries(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): number {
  const eventDays = new Set(plan.events.map((ev) => ev.date));
  const slipDays = [...new Set(plan.events.filter((ev) => ev.type === 'slip' && ev.date <= today).map((ev) => ev.date))];
  let count = 0;
  for (const s of slipDays) {
    for (let d = addDays(s, 1), i = 0; d <= today && i < OLD_MAX_WALK; d = addDays(d, 1), i++) {
      if (!eventDays.has(d) && !oldScheduledOn(entry, d)) continue;
      if (avoidedOn(plan, d) > 0 && !slipOn(plan, d)) count++;
      break;
    }
  }
  return count;
}
