import { describe, expect, it } from 'vitest';
import {
  completeOnboarding,
  dismissWeeklyReview,
  levelUpHabit,
  logDay,
  recordScorecardRun,
  recordWeeklyReview,
  setFeel,
  setSize,
  shrinkHabit,
} from './commands';
import { DomainError } from './errors';
import { latestRun } from './scorecardRuns';
import { NOW_ISO, TODAY, back, checkIn, idGen, makeCtx, makeData, makeEntry, makeHabit, sleep, wake } from './testFactories';
import type { AppData, CheckIn, Ctx, DateKey, Feel } from './types';

// TODAY is Thursday 22/10/2026, so the review week is the one of Monday 12/10.
const REVIEW_WEEK = '2026-10-12';

function failure(f: () => unknown): { code: string; detail: unknown } {
  try {
    f();
  } catch (e) {
    if (e instanceof DomainError) return { code: e.code, detail: e.detail };
    throw e;
  }
  throw new Error('expected a DomainError');
}

function deepFreeze<T>(x: T): T {
  if (typeof x === 'object' && x !== null) {
    Object.values(x).forEach(deepFreeze);
    Object.freeze(x);
  }
  return x;
}

const done = (date: DateKey, feel?: Feel, asked?: true): CheckIn => ({
  ...(checkIn('h', date, 'done') as Extract<CheckIn, { status: 'done' }>),
  ...(feel ? { feel } : {}),
  ...(asked ? { feelAsked: asked } : {}),
});

const withHabit = (checkIns: CheckIn[] = []): AppData =>
  makeData({ habits: [makeHabit({ id: 'h', startDate: back(30) }), makeHabit({ id: 'other', startDate: back(30) })], checkIns });

const at = (data: AppData, date: DateKey, habitId = 'h') => data.checkIns[`${habitId}|${date}`];

describe('setFeel', () => {
  const ctx = makeCtx();

  it('sets, changes and clears the feel, keeping feelAsked', () => {
    const data = deepFreeze(withHabit([done(TODAY, undefined, true)]));
    const light = setFeel(data, { habitId: 'h', date: TODAY, feel: 'light' }, ctx);
    expect(at(light, TODAY)).toMatchObject({ status: 'done', feel: 'light', feelAsked: true });
    const heavy = setFeel(light, { habitId: 'h', date: TODAY, feel: 'heavy' }, ctx);
    expect(at(heavy, TODAY)).toMatchObject({ feel: 'heavy', feelAsked: true });
    const cleared = setFeel(heavy, { habitId: 'h', date: TODAY, feel: null }, ctx);
    expect(at(cleared, TODAY)).not.toHaveProperty('feel');
    expect(at(cleared, TODAY)).toMatchObject({ feelAsked: true, size: 'twoMinute' });
  });

  it('is a no-op for the same value, and for clearing nothing', () => {
    const data = withHabit([done(TODAY, 'right'), done(back(1))]);
    expect(setFeel(data, { habitId: 'h', date: TODAY, feel: 'right' }, ctx)).toBe(data);
    expect(setFeel(data, { habitId: 'h', date: back(1), feel: null }, ctx)).toBe(data);
  });

  it('works on any loggable day, and never past the backfill window', () => {
    const data = withHabit([done(back(7)), done(back(8))]);
    expect(at(setFeel(data, { habitId: 'h', date: back(7), feel: 'light' }, ctx), back(7))).toMatchObject({ feel: 'light' });
    expect(failure(() => setFeel(data, { habitId: 'h', date: back(8), feel: 'light' }, ctx)).code).toBe('DATE_NOT_LOGGABLE');
    expect(failure(() => setFeel(data, { habitId: 'h', date: back(-1), feel: 'light' }, ctx)).code).toBe('DATE_NOT_LOGGABLE');
  });

  it('needs a done check-in of a known habit and a known feel', () => {
    const data = withHabit([checkIn('h', back(1), 'missed'), checkIn('h', back(2), 'skipped'), done(TODAY)]);
    expect(failure(() => setFeel(data, { habitId: 'h', date: back(1), feel: 'light' }, ctx))).toEqual({
      code: 'INVALID_INPUT',
      detail: { reason: 'notDone' },
    });
    expect(failure(() => setFeel(data, { habitId: 'h', date: back(2), feel: 'light' }, ctx)).detail).toEqual({ reason: 'notDone' });
    expect(failure(() => setFeel(data, { habitId: 'h', date: back(3), feel: 'light' }, ctx)).detail).toEqual({ reason: 'notDone' });
    expect(failure(() => setFeel(data, { habitId: 'h', date: TODAY, feel: 'tired' as Feel }, ctx))).toEqual({
      code: 'INVALID_INPUT',
      detail: { reason: 'feel' },
    });
    expect(failure(() => setFeel(data, { habitId: 'nobody', date: TODAY, feel: 'light' }, ctx))).toEqual({
      code: 'NOT_FOUND',
      detail: { habitId: 'nobody' },
    });
  });
});

describe('logDay and setSize keep the feel only on a done day', () => {
  const ctx = makeCtx();

  it('askFeel writes feelAsked on a done log', () => {
    const data = logDay(withHabit(), { habitId: 'h', date: TODAY, status: 'done', askFeel: true }, ctx);
    expect(at(data, TODAY)).toMatchObject({ status: 'done', feelAsked: true });
    const plain = logDay(withHabit(), { habitId: 'h', date: TODAY, status: 'done' }, ctx);
    expect(at(plain, TODAY)).not.toHaveProperty('feelAsked');
  });

  it('done over done keeps both, whatever size', () => {
    const data = logDay(withHabit([done(TODAY, 'heavy', true)]), { habitId: 'h', date: TODAY, status: 'done', size: 'more' }, ctx);
    expect(at(data, TODAY)).toMatchObject({ status: 'done', size: 'more', feel: 'heavy', feelAsked: true });
  });

  it('done over missed or skipped has neither, and any other replacement drops them', () => {
    const missed = { ...checkIn('h', TODAY, 'missed'), feel: 'heavy', feelAsked: true } as unknown as CheckIn;
    const overMissed = logDay(withHabit([missed]), { habitId: 'h', date: TODAY, status: 'done' }, ctx);
    expect(at(overMissed, TODAY)).not.toHaveProperty('feel');
    expect(at(overMissed, TODAY)).not.toHaveProperty('feelAsked');
    const skipped = logDay(withHabit([done(TODAY, 'light', true)]), { habitId: 'h', date: TODAY, status: 'skipped' }, ctx);
    expect(at(skipped, TODAY)).toEqual({ ...checkIn('h', TODAY, 'skipped'), loggedAt: NOW_ISO });
  });

  it('a done log that asks marks the day on progress, which a later level change leaves alone', () => {
    const asked = logDay(withHabit(), { habitId: 'h', date: TODAY, status: 'done', askFeel: true }, ctx);
    expect(asked.progress.feelAskedOn).toBe(TODAY);
    expect(logDay(withHabit(), { habitId: 'h', date: TODAY, status: 'done' }, ctx).progress).not.toHaveProperty('feelAskedOn');
    // A second log the same day keeps the progress record as it is.
    expect(logDay(asked, { habitId: 'other', date: TODAY, status: 'done', askFeel: true }, ctx).progress).toBe(asked.progress);
    const shrunk = shrinkHabit(asked, { id: 'h', text: 'Chỉ mở sách' }, ctx);
    expect(at(shrunk, TODAY)).not.toHaveProperty('feelAsked');
    expect(shrunk.progress.feelAskedOn).toBe(TODAY);
  });

  it('setSize keeps both', () => {
    const data = setSize(withHabit([done(TODAY, 'light', true)]), { habitId: 'h', date: TODAY, size: 'more' }, ctx);
    expect(at(data, TODAY)).toMatchObject({ size: 'more', feel: 'light', feelAsked: true });
  });
});

describe('shrinkHabit and levelUpHabit', () => {
  const ctx = makeCtx();

  it.each([
    ['shrinkHabit', shrinkHabit],
    ['levelUpHabit', levelUpHabit],
  ] as const)("%s clears today's feel and feelAsked of that habit only, in the same command", (_name, cmd) => {
    const data = deepFreeze(
      withHabit([done(TODAY, 'heavy', true), done(back(1), 'heavy', true), { ...done(TODAY, 'light', true), habitId: 'other' } as CheckIn]),
    );
    const next = cmd(data, { id: 'h', text: 'Chỉ mở sách' }, ctx);
    expect(at(next, TODAY)).toEqual(checkIn('h', TODAY, 'done'));
    expect(at(next, back(1))).toMatchObject({ feel: 'heavy', feelAsked: true });
    expect(at(next, TODAY, 'other')).toMatchObject({ feel: 'light', feelAsked: true });
    expect(next.habits.h?.levels.at(-1)).toMatchObject({ from: TODAY, text: 'Chỉ mở sách' });
  });

  it('leaves the check-ins alone when today has no feel', () => {
    const data = withHabit([done(TODAY)]);
    expect(shrinkHabit(data, { id: 'h', text: 'Chỉ mở sách' }, ctx).checkIns).toBe(data.checkIns);
  });
});

describe('recordWeeklyReview', () => {
  const ctx = makeCtx();
  const data = (() => {
    const d = withHabit();
    return { ...d, progress: { ...d.progress, onboardingStep: 'done' as const } };
  })();

  it('creates the record on the first save, even with nothing typed (Xong)', () => {
    const next = recordWeeklyReview(data, { week: REVIEW_WEEK }, ctx);
    expect(next.weeklyReviews).toEqual({ [REVIEW_WEEK]: { week: REVIEW_WEEK, at: NOW_ISO } });
    const typed = recordWeeklyReview(data, { week: REVIEW_WEEK, helped: '  Để sách sẵn  ', hard: '', next: 'Giãn cơ' }, ctx);
    expect(typed.weeklyReviews[REVIEW_WEEK]).toEqual({ week: REVIEW_WEEK, at: NOW_ISO, helped: 'Để sách sẵn', next: 'Giãn cơ' });
  });

  it('updates one field, keeps the ones left undefined, and clears an emptied one', () => {
    const first = recordWeeklyReview(data, { week: REVIEW_WEEK, helped: 'Để sách sẵn', next: 'Giãn cơ' }, ctx);
    const later = makeCtx({ now: '2026-10-22T05:00:00.000Z' });
    const second = recordWeeklyReview(first, { week: REVIEW_WEEK, hard: 'Về muộn' }, later);
    expect(second.weeklyReviews[REVIEW_WEEK]).toEqual({
      week: REVIEW_WEEK,
      at: '2026-10-22T05:00:00.000Z',
      helped: 'Để sách sẵn',
      hard: 'Về muộn',
      next: 'Giãn cơ',
    });
    const cleared = recordWeeklyReview(second, { week: REVIEW_WEEK, next: '   ' }, later);
    expect(cleared.weeklyReviews[REVIEW_WEEK]).not.toHaveProperty('next');
  });

  it('caps a note at 200 characters', () => {
    const next = recordWeeklyReview(data, { week: REVIEW_WEEK, hard: `  ${'á'.repeat(240)}` }, ctx);
    expect(next.weeklyReviews[REVIEW_WEEK]?.hard).toBe('á'.repeat(200));
  });

  it('is a no-op when nothing changes, so at stays the last real save', () => {
    const first = recordWeeklyReview(data, { week: REVIEW_WEEK, helped: 'Để sách sẵn' }, ctx);
    const later = makeCtx({ now: '2026-10-22T05:00:00.000Z' });
    expect(recordWeeklyReview(first, { week: REVIEW_WEEK }, later)).toBe(first);
    expect(recordWeeklyReview(first, { week: REVIEW_WEEK, helped: ' Để sách sẵn ' }, later)).toBe(first);
  });

  it('rejects a week that is not a Monday, or one after the review week', () => {
    expect(failure(() => recordWeeklyReview(data, { week: '2026-10-13' }, ctx))).toEqual({ code: 'INVALID_INPUT', detail: { reason: 'week' } });
    expect(failure(() => recordWeeklyReview(data, { week: 'tuần trước' }, ctx)).detail).toEqual({ reason: 'week' });
    // This week is still running on a Thursday.
    expect(failure(() => recordWeeklyReview(data, { week: '2026-10-19' }, ctx)).detail).toEqual({ reason: 'week' });
  });

  it('rejects an unsaved old week and a week with nothing to review', () => {
    expect(failure(() => recordWeeklyReview(data, { week: '2026-10-05', next: 'x' }, ctx))).toEqual({
      code: 'INVALID_INPUT',
      detail: { reason: 'notReviewable' },
    });
    const young = makeData({ habits: [makeHabit({ id: 'h', startDate: '2026-10-17' })] });
    const youngDone = { ...young, progress: { ...young.progress, onboardingStep: 'done' as const } };
    expect(failure(() => recordWeeklyReview(youngDone, { week: REVIEW_WEEK }, ctx)).detail).toEqual({ reason: 'notReviewable' });
  });

  it('lets an R1 left open across the Saturday -> Sunday rollover save its week, for that Sunday only', () => {
    const sunday = makeCtx({ today: '2026-10-25' });
    // From Sunday the review week is 19/10, but 12/10 was the review week until yesterday.
    const next = recordWeeklyReview(data, { week: REVIEW_WEEK, helped: 'Để sách sẵn từ tối' }, sunday);
    expect(next.weeklyReviews[REVIEW_WEEK]?.helped).toBe('Để sách sẵn từ tối');
    expect(recordWeeklyReview(data, { week: '2026-10-19' }, sunday).weeklyReviews['2026-10-19']).toBeDefined();
    // A week before that, and the same week from Monday on, are gone.
    expect(failure(() => recordWeeklyReview(data, { week: '2026-10-05' }, sunday)).detail).toEqual({ reason: 'notReviewable' });
    const monday = makeCtx({ today: '2026-10-26' });
    expect(failure(() => recordWeeklyReview(data, { week: REVIEW_WEEK }, monday)).detail).toEqual({ reason: 'notReviewable' });
    // Saved once, the week stays editable like any saved week.
    expect(recordWeeklyReview(next, { week: REVIEW_WEEK, hard: 'Về muộn' }, monday).weeklyReviews[REVIEW_WEEK]?.hard).toBe('Về muộn');
  });

  it('edits a saved old week (notes mode)', () => {
    const old = { ...data, weeklyReviews: { '2026-10-05': { week: '2026-10-05', at: '2026-10-11T14:00:00.000Z', next: 'Giãn cơ' } } };
    const next = recordWeeklyReview(old, { week: '2026-10-05', next: 'Giãn cơ ngay khi thay đồ' }, ctx);
    expect(next.weeklyReviews['2026-10-05']).toEqual({ week: '2026-10-05', at: NOW_ISO, next: 'Giãn cơ ngay khi thay đồ' });
  });
});

describe('dismissWeeklyReview', () => {
  const ctx = makeCtx();

  it('records the week, once', () => {
    const data = makeData();
    const next = dismissWeeklyReview(data, { week: REVIEW_WEEK }, ctx);
    expect(next.progress.reviewDismissedWeek).toBe(REVIEW_WEEK);
    expect(dismissWeeklyReview(next, { week: REVIEW_WEEK }, ctx)).toBe(next);
    expect(dismissWeeklyReview(next, { week: '2026-10-19' }, ctx).progress.reviewDismissedWeek).toBe('2026-10-19');
  });

  it('rejects a week that is not a Monday', () => {
    expect(failure(() => dismissWeeklyReview(makeData(), { week: '2026-10-18' }, ctx))).toEqual({
      code: 'INVALID_INPUT',
      detail: { reason: 'week' },
    });
  });
});

describe('recordScorecardRun', () => {
  const day = makeData({ entries: [wake({ rating: '=' }), makeEntry({ id: 'e1', label: 'Pha cà phê', rating: '+' }), sleep()] });
  const ctxOn = (today: DateKey, now: string, newId = idGen('run')): Ctx => makeCtx({ today, now, newId });

  it('records the first run as the baseline, then re-runs', () => {
    const first = recordScorecardRun(day, {}, ctxOn(back(40), '2026-09-12T13:00:00.000Z'));
    expect(Object.values(first.scorecardRuns)).toEqual([
      {
        id: 'run-1',
        kind: 'baseline',
        on: back(40),
        at: '2026-09-12T13:00:00.000Z',
        entries: [
          { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
          { id: 'e1', label: 'Pha cà phê', rating: '+' },
          { id: 'sleep', label: 'Đi ngủ', rating: null, role: 'sleep' },
        ],
      },
    ]);
    const second = recordScorecardRun(first, {}, ctxOn(TODAY, NOW_ISO, idGen('next')));
    expect(latestRun(second)).toMatchObject({ id: 'next-1', kind: 'rerun', on: TODAY, at: NOW_ISO });
    expect(Object.keys(second.scorecardRuns)).toHaveLength(2);
  });

  it('replaces a re-run recorded the same day in place, keeping its id', () => {
    const base = recordScorecardRun(day, {}, ctxOn(back(40), '2026-09-12T13:00:00.000Z'));
    const morning = recordScorecardRun(base, {}, ctxOn(TODAY, '2026-10-22T01:00:00.000Z', idGen('am')));
    const rated = { ...morning, entries: { ...morning.entries, e1: { ...makeEntry({ id: 'e1', label: 'Pha trà', rating: '-' }) } } };
    const evening = recordScorecardRun(rated, {}, ctxOn(TODAY, '2026-10-22T13:00:00.000Z', idGen('pm')));
    expect(Object.keys(evening.scorecardRuns).sort()).toEqual(['am-1', 'run-1']);
    expect(latestRun(evening)).toMatchObject({
      id: 'am-1',
      kind: 'rerun',
      at: '2026-10-22T13:00:00.000Z',
      entries: [expect.anything(), { id: 'e1', label: 'Pha trà', rating: '-' }, expect.anything()],
    });
  });

  it('never replaces the baseline, even on the same day', () => {
    const base = recordScorecardRun(day, {}, ctxOn(TODAY, '2026-10-22T01:00:00.000Z'));
    const again = recordScorecardRun(base, {}, ctxOn(TODAY, '2026-10-22T02:00:00.000Z', idGen('again')));
    expect(Object.values(again.scorecardRuns).map((r) => r.kind).sort()).toEqual(['baseline', 'rerun']);
  });

  it('needs a non-bookend entry', () => {
    const bookends = makeData({ entries: [wake(), sleep(), makeEntry({ id: 'old', archivedAt: NOW_ISO })] });
    expect(failure(() => recordScorecardRun(bookends, {}, makeCtx()))).toEqual({ code: 'INVALID_INPUT', detail: { reason: 'empty' } });
  });

  it('never mutates its input', () => {
    const frozen = deepFreeze(structuredClone(day));
    expect(() => recordScorecardRun(frozen, {}, makeCtx())).not.toThrow();
  });
});

describe('completeOnboarding', () => {
  it('records one baseline, once', () => {
    const data = makeData({ entries: [wake(), makeEntry({ id: 'e1', label: 'Pha cà phê', rating: '+' }), sleep()] });
    const ctx = makeCtx({ newId: idGen('base') });
    const once = completeOnboarding(data, {}, ctx);
    expect(once.progress.onboardingStep).toBe('done');
    expect(Object.values(once.scorecardRuns)).toEqual([
      expect.objectContaining({ id: 'base-1', kind: 'baseline', on: TODAY, at: NOW_ISO }),
    ]);
    const twice = completeOnboarding(once, {}, makeCtx({ newId: idGen('again') }));
    expect(twice.scorecardRuns).toEqual(once.scorecardRuns);
  });

  it('records no run for a day of bookends only', () => {
    expect(completeOnboarding(makeData({ entries: [wake(), sleep()] }), {}, makeCtx()).scorecardRuns).toEqual({});
  });
});
