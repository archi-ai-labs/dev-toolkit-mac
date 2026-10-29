import { describe, expect, it } from 'vitest';
import { childrenOf, dayStacks } from './anchors';
import {
  ackRhythm,
  addEntry,
  addTask,
  archiveEntry,
  archiveIdentity,
  changeSchedule,
  clearDay,
  completeOnboarding,
  completeTask,
  createBookends,
  createHabitFromDraft,
  dismissBackfill,
  dismissBackupReminder,
  editCurrentLevel,
  finishListing,
  finishRating,
  levelUpHabit,
  logDay,
  markExported,
  moveEntry,
  pauseHabit,
  placeEntryByTime,
  rateEntry,
  reanchorHabit,
  restoreIdentity,
  resumeHabit,
  retireHabit,
  setOnboardingStep,
  setSize,
  shrinkHabit,
  uncompleteTask,
  updateEntry,
  updateHabit,
  updateSettings,
  upsertIdentity,
} from './commands';
import { emptyData } from './empty';
import { isDomainError } from './errors';
import { isPaused } from './schedule';
import { sortedEntries } from './scorecard';
import { MAX_TEXT } from './textLimit';
import {
  NOW_ISO,
  TODAY,
  back,
  checkIn,
  completeDraft,
  doneRange,
  entryIn,
  entryRef,
  habitIn,
  habitRef,
  hm,
  makeCtx,
  makeData,
  makeEntry,
  makeHabit,
  makeIdentity,
  sleep,
  wake,
} from './testFactories';
import type { AppData, Command } from './types';

function deepFreeze<T>(o: T): T {
  if (o && typeof o === 'object' && !Object.isFrozen(o)) {
    Object.freeze(o);
    for (const v of Object.values(o)) deepFreeze(v);
  }
  return o;
}

/** Runs a command on a frozen copy, so any mutation of the input throws. */
function run<I>(cmd: Command<I>, data: AppData, input: I, ctx = makeCtx()): AppData {
  return cmd(deepFreeze(structuredClone(data)), input, ctx);
}

function codeOf(f: () => unknown): string {
  try {
    f();
    return 'ok';
  } catch (e) {
    return isDomainError(e) ? e.code : String(e);
  }
}

const order = (data: AppData) => sortedEntries(data.entries).map((e) => e.id);
const stack = (data: AppData) => dayStacks(data).map((s) => [s.entry.id, ...s.habits.map((h) => h.id)].join(' '));

/** wake, e1 07:00, e2 07:30, e3 08:00, sleep. */
const scorecard = () =>
  makeData({
    entries: [
      wake(),
      makeEntry({ id: 'e1', order: 2000, label: 'Pha cà phê', timeMin: hm(7), location: 'bàn ăn' }),
      makeEntry({ id: 'e2', order: 3000, label: 'Ăn sáng', timeMin: hm(7, 30) }),
      makeEntry({ id: 'e3', order: 4000, label: 'Ra khỏi nhà', timeMin: hm(8) }),
      sleep(),
    ],
  });

describe('scorecard commands', () => {
  it('createBookends creates wake and sleep once, without a time: O2 asks for both', () => {
    const first = run(createBookends, emptyData(NOW_ISO), {});
    expect(sortedEntries(first.entries).map((e) => [e.role, e.label, e.timeMin, e.order, e.kind, e.schedule])).toEqual([
      ['wake', 'Thức dậy', undefined, 1000, 'action', { kind: 'daily' }],
      ['sleep', 'Đi ngủ', undefined, 1_000_000, 'action', { kind: 'daily' }],
    ]);
    expect(sortedEntries(first.entries).every((e) => !('timeMin' in e))).toBe(true);
    expect(createBookends(first, {}, makeCtx())).toBe(first);
  });

  it('createBookends takes the times it is given', () => {
    const timed = run(createBookends, emptyData(NOW_ISO), { wakeMin: hm(6, 30), sleepMin: hm(23) });
    expect(sortedEntries(timed.entries).map((e) => [e.role, e.timeMin])).toEqual([
      ['wake', hm(6, 30)],
      ['sleep', hm(23)],
    ]);
    expect(codeOf(() => run(createBookends, emptyData(NOW_ISO), { wakeMin: 1440 }))).toBe('INVALID_INPUT');
  });

  it('addEntry inserts after the caret, before sleep by default, with defaults', () => {
    const data = scorecard();
    const a = run(addEntry, data, { id: 'n1', label: '  đánh răng ', afterId: 'wake', timeMin: hm(6, 45) });
    expect(order(a)).toEqual(['wake', 'n1', 'e1', 'e2', 'e3', 'sleep']);
    expect(entryIn(a, 'n1')).toEqual({
      id: 'n1',
      order: 1500,
      label: 'đánh răng',
      kind: 'action',
      timeMin: hm(6, 45),
      schedule: { kind: 'daily' },
      rating: null,
      createdAt: NOW_ISO,
      updatedAt: NOW_ISO,
    });
    const b = run(addEntry, data, { label: 'Tắm', kind: 'event', location: 'phòng tắm', schedule: { kind: 'custom', days: [0, 1, 2, 3, 4, 5, 6] } });
    expect(order(b)).toEqual(['wake', 'e1', 'e2', 'e3', 'id-1', 'sleep']);
    expect(entryIn(b, 'id-1')).toMatchObject({ kind: 'event', location: 'phòng tắm', schedule: { kind: 'daily' } });
    // Even after the sleep bookend, it lands before it.
    expect(order(run(addEntry, data, { id: 'z', label: 'Muộn', afterId: 'sleep' })).at(-2)).toBe('z');
  });

  it('addEntry rejects bad input', () => {
    const data = scorecard();
    expect(codeOf(() => run(addEntry, data, { label: '   ' }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(addEntry, data, { label: 'x', afterId: 'nope' }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(addEntry, data, { label: 'x', timeMin: 1440 }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(addEntry, data, { label: 'x', schedule: { kind: 'custom', days: [] } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(addEntry, data, { id: 'e1', label: 'x' }))).toBe('INVALID_INPUT');
  });

  it('updateEntry patches fields and clears optional ones with undefined or empty text', () => {
    const data = scorecard();
    const a = run(
      updateEntry,
      data,
      { id: 'e1', patch: { label: 'Pha trà', kind: 'event', durationMin: 5, ratingNote: ' vội ', oftenRushed: true, schedule: { kind: 'custom', days: [1, 2, 3, 4, 5] } } },
      makeCtx({ now: '2026-10-22T04:00:00.000Z' }),
    );
    expect(entryIn(a, 'e1')).toMatchObject({
      label: 'Pha trà',
      kind: 'event',
      durationMin: 5,
      ratingNote: 'vội',
      oftenRushed: true,
      schedule: { kind: 'weekdays' },
      updatedAt: '2026-10-22T04:00:00.000Z',
      timeMin: hm(7),
    });
    const b = run(updateEntry, a, { id: 'e1', patch: { timeMin: undefined, location: '', oftenRushed: false, label: undefined } });
    const e = entryIn(b, 'e1');
    expect(e.timeMin).toBeUndefined();
    expect(e.location).toBeUndefined();
    expect(e.oftenRushed).toBeUndefined();
    expect(e.label).toBe('Pha trà');
    expect('timeMin' in e).toBe(false);
  });

  it('updateEntry edits a bookend label and time, and rejects bad values', () => {
    const data = scorecard();
    const a = run(updateEntry, data, { id: 'wake', patch: { label: 'Chuông báo thức reo', timeMin: hm(6) } });
    expect(entryIn(a, 'wake')).toMatchObject({ role: 'wake', label: 'Chuông báo thức reo', timeMin: hm(6), order: 1000 });
    expect(codeOf(() => run(updateEntry, data, { id: 'e1', patch: { label: ' ' } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateEntry, data, { id: 'e1', patch: { timeMin: -1 } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateEntry, data, { id: 'nope', patch: {} }))).toBe('NOT_FOUND');
  });

  it('updateEntry sets and clears the icon, and never puts one on a bookend', () => {
    const data = scorecard();
    const a = run(updateEntry, data, { id: 'e1', patch: { icon: 'tea' } });
    expect(entryIn(a, 'e1').icon).toBe('tea');
    expect(entryIn(run(updateEntry, a, { id: 'e1', patch: { icon: 'dot' } }), 'e1').icon).toBe('dot');
    expect('icon' in entryIn(run(updateEntry, a, { id: 'e1', patch: { icon: undefined } }), 'e1')).toBe(false);
    expect(codeOf(() => run(updateEntry, data, { id: 'e1', patch: { icon: 'rocket' as never } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateEntry, data, { id: 'wake', patch: { icon: 'alarm' } }))).toBe('INVALID_INPUT');
  });

  it('moveEntry swaps with a neighbour, never moves bookends or crosses them', () => {
    const data = scorecard();
    expect(order(run(moveEntry, data, { id: 'e2', dir: 'up' }))).toEqual(['wake', 'e2', 'e1', 'e3', 'sleep']);
    expect(order(run(moveEntry, data, { id: 'e2', dir: 'down' }))).toEqual(['wake', 'e1', 'e3', 'e2', 'sleep']);
    expect(moveEntry(data, { id: 'e1', dir: 'up' }, makeCtx())).toBe(data);
    expect(moveEntry(data, { id: 'e3', dir: 'down' }, makeCtx())).toBe(data);
    expect(moveEntry(data, { id: 'wake', dir: 'down' }, makeCtx())).toBe(data);
    expect(moveEntry(data, { id: 'sleep', dir: 'up' }, makeCtx())).toBe(data);
  });

  it('placeEntryByTime moves an entry to where its time belongs', () => {
    const data = run(addEntry, scorecard(), { id: 'late', label: 'Ăn sáng sớm', timeMin: hm(7, 15) });
    expect(order(data)).toEqual(['wake', 'e1', 'e2', 'e3', 'late', 'sleep']);
    expect(order(run(placeEntryByTime, data, { id: 'late' }))).toEqual(['wake', 'e1', 'late', 'e2', 'e3', 'sleep']);
    expect(placeEntryByTime(data, { id: 'wake' }, makeCtx())).toBe(data);
  });

  it('rateEntry sets the rating and an optional note', () => {
    const a = run(rateEntry, scorecard(), { id: 'e1', rating: '+', note: ' giúp tỉnh ' });
    expect(entryIn(a, 'e1')).toMatchObject({ rating: '+', ratingNote: 'giúp tỉnh' });
    const b = run(rateEntry, a, { id: 'e1', rating: null });
    expect(entryIn(b, 'e1')).toMatchObject({ rating: null, ratingNote: 'giúp tỉnh' });
    expect(entryIn(run(rateEntry, a, { id: 'e1', rating: '-', note: '' }), 'e1').ratingNote).toBeUndefined();
    expect(codeOf(() => run(rateEntry, a, { id: 'e1', rating: '?' as never }))).toBe('INVALID_INPUT');
  });

  it('progress commands stamp the right fields', () => {
    const ctx = makeCtx();
    const data = scorecard();
    expect(run(finishListing, data, {}, ctx).progress.listedAt).toBe(NOW_ISO);
    expect(run(finishRating, data, {}, ctx).progress.ratedAt).toBe(NOW_ISO);
    expect(run(setOnboardingStep, data, { step: 'rate' }).progress.onboardingStep).toBe('rate');
    expect(codeOf(() => run(setOnboardingStep, data, { step: 'nope' as never }))).toBe('INVALID_INPUT');
    const done = run(completeOnboarding, data, {});
    expect(done.progress).toMatchObject({ onboardingStep: 'done', firstHabitPromptAt: NOW_ISO });
    const again = run(completeOnboarding, done, {}, makeCtx({ now: '2026-10-23T00:00:00.000Z' }));
    expect(again.progress.firstHabitPromptAt).toBe(NOW_ISO);
    expect(run(dismissBackfill, data, {}).progress.backfillDismissedOn).toBe(TODAY);
    expect(run(dismissBackupReminder, data, {}).progress.backupReminderDismissedOn).toBe(TODAY);
    expect(run(markExported, data, {}).progress.lastExportAt).toBe(NOW_ISO);
  });
});

describe('archiveEntry', () => {
  /** e1 carries a1, a2 (and a retired one); e2 carries b1. */
  const anchored = () => {
    const base = scorecard();
    return makeData({
      entries: Object.values(base.entries),
      habits: [
        makeHabit({ id: 'a2', anchor: entryRef('e1'), stackOrder: 5 }),
        makeHabit({ id: 'a1', anchor: entryRef('e1'), stackOrder: 2 }),
        makeHabit({ id: 'aR', anchor: entryRef('e1'), stackOrder: 1, lifecycle: 'retired' }),
        makeHabit({ id: 'a1c', anchor: habitRef('a1'), stackOrder: 1 }),
        makeHabit({ id: 'b1', anchor: entryRef('e2'), stackOrder: 3 }),
      ],
    });
  };

  it('archives an entry without dependents', () => {
    const a = run(archiveEntry, scorecard(), { id: 'e3' });
    expect(entryIn(a, 'e3').archivedAt).toBe(NOW_ISO);
    expect(order(a)).toEqual(['wake', 'e1', 'e2', 'sleep']);
  });

  it('refuses bookends and unknown entries', () => {
    expect(codeOf(() => run(archiveEntry, scorecard(), { id: 'wake' }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(archiveEntry, scorecard(), { id: 'sleep' }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(archiveEntry, scorecard(), { id: 'nope' }))).toBe('NOT_FOUND');
  });

  it('throws ANCHOR_HAS_DEPENDENTS listing the habits when reanchorTo is missing', () => {
    try {
      run(archiveEntry, anchored(), { id: 'e1' });
      expect.unreachable();
    } catch (e) {
      expect(isDomainError(e, 'ANCHOR_HAS_DEPENDENTS')).toBe(true);
      expect((e as { detail: unknown }).detail).toEqual({ entryId: 'e1', habitIds: ['a1', 'a2'] });
    }
  });

  it('re-anchors dependents after the target children, keeping their order and their own stacks', () => {
    const a = run(archiveEntry, anchored(), { id: 'e1', reanchorTo: entryRef('e2') });
    expect(entryIn(a, 'e1').archivedAt).toBe(NOW_ISO);
    expect(stack(a)).toEqual(['wake', 'e2 b1 a1 a1c a2', 'e3', 'sleep']);
    expect(habitIn(a, 'a1')).toMatchObject({ anchor: entryRef('e2'), stackOrder: 4 });
    expect(habitIn(a, 'a2')).toMatchObject({ anchor: entryRef('e2'), stackOrder: 5 });
    // The retired habit keeps pointing at the archived entry, as history.
    expect(habitIn(a, 'aR').anchor).toEqual(entryRef('e1'));
  });

  it('can re-anchor to a consistent habit elsewhere but never into the moving stack', () => {
    const data = anchored();
    const withReps = { ...data, checkIns: Object.fromEntries(doneRange('b1', back(30), back(1)).map((c) => [`b1|${c.date}`, c])) };
    const a = run(archiveEntry, withReps, { id: 'e1', reanchorTo: habitRef('b1') });
    expect(childrenOf(a, habitRef('b1')).map((h) => h.id)).toEqual(['a1', 'a2']);
    expect(codeOf(() => run(archiveEntry, withReps, { id: 'e1', reanchorTo: habitRef('a1c') }))).toBe('ANCHOR_CYCLE');
    expect(codeOf(() => run(archiveEntry, data, { id: 'e1', reanchorTo: entryRef('sleep') }))).toBe('ANCHOR_NOT_ELIGIBLE');
    expect(codeOf(() => run(archiveEntry, data, { id: 'e1', reanchorTo: entryRef('e1') }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(archiveEntry, data, { id: 'e1', reanchorTo: habitRef('b1') }))).toBe('ANCHOR_NOT_ELIGIBLE');
  });
});

describe('identities', () => {
  it('upsertIdentity creates, updates and avoids duplicates', () => {
    const data = makeData();
    const a = run(upsertIdentity, data, { statement: ' chạy bộ ', desiredOutcome: 'chạy 10 km' });
    expect(a.identities['id-1']).toEqual({
      id: 'id-1',
      statement: 'chạy bộ',
      desiredOutcome: 'chạy 10 km',
      order: 2,
      createdAt: NOW_ISO,
      updatedAt: NOW_ISO,
    });
    const same = run(upsertIdentity, a, { statement: 'Chạy bộ' });
    expect(Object.keys(same.identities)).toHaveLength(2);
    const edited = run(upsertIdentity, a, { id: 'id-1', statement: 'chạy bộ mỗi sáng', desiredOutcome: '' });
    expect(edited.identities['id-1']).toMatchObject({ statement: 'chạy bộ mỗi sáng' });
    expect(edited.identities['id-1']?.desiredOutcome).toBeUndefined();
    expect(codeOf(() => run(upsertIdentity, data, { statement: '' }))).toBe('INVALID_INPUT');
  });

  it('archiveIdentity refuses while live habits exist; restore brings it back', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', lifecycle: 'paused', pauses: [{ from: back(1) }] })] });
    expect(codeOf(() => run(archiveIdentity, data, { id: 'ident' }))).toBe('INVALID_INPUT');
    const retired = run(retireHabit, data, { id: 'h' });
    const archived = run(archiveIdentity, retired, { id: 'ident' });
    expect(archived.identities.ident?.archivedAt).toBe(NOW_ISO);
    const restored = run(restoreIdentity, archived, { id: 'ident' });
    expect(restored.identities.ident?.archivedAt).toBeUndefined();
    expect(restoreIdentity(restored, { id: 'ident' }, makeCtx())).toBe(restored);
    expect(codeOf(() => run(archiveIdentity, data, { id: 'nope' }))).toBe('NOT_FOUND');
  });
});

describe('createHabitFromDraft', () => {
  it('creates the identity, the tasks, the start date and the stack order, and marks the entry rushed', () => {
    const data = makeData({ habits: [makeHabit({ id: 'sib', anchor: entryRef('e1'), stackOrder: 1 })] });
    const draft = completeDraft({
      identity: { statement: 'người đọc nhiều' },
      anchorRushed: true,
      laws: { obvious: { cue: 'Đặt sách lên bàn ăn' }, easy: { prep: 'Kẹp sẵn bút chì' } },
    });
    const a = run(createHabitFromDraft, data, { draft, id: 'new' }, makeCtx({ nowMin: hm(6) }));
    const h = habitIn(a, 'new');
    expect(h).toMatchObject({
      identityId: 'id-1',
      startDate: TODAY,
      stackOrder: 2,
      levels: [{ from: TODAY, text: 'Mở sách, đọc 1 trang', reason: 'start' }],
      schedules: [{ from: TODAY, value: { kind: 'daily' } }],
      lifecycle: 'active',
    });
    expect(h.tasks.map((t) => [t.lever, t.text])).toEqual([
      ['obvious', 'Đặt sách lên bàn ăn'],
      ['easy', 'Kẹp sẵn bút chì'],
    ]);
    expect(a.identities['id-1']?.statement).toBe('người đọc nhiều');
    expect(entryIn(a, 'e1').oftenRushed).toBe(true);
    expect(stack(a)[1]).toBe('e1 sib new');
  });

  it('starts tomorrow when the anchor passed already', () => {
    const a = run(createHabitFromDraft, makeData(), { draft: completeDraft(), id: 'h' }, makeCtx({ nowMin: hm(20) }));
    expect(habitIn(a, 'h').startDate).toBe(back(-1));
  });

  it('rejects incomplete and re-anchor drafts', () => {
    expect(codeOf(() => run(createHabitFromDraft, makeData(), { draft: completeDraft({ location: '' }) }))).toBe('DRAFT_INCOMPLETE');
    expect(codeOf(() => run(createHabitFromDraft, makeData(), { draft: completeDraft({ mode: 'reanchor' }) }))).toBe('INVALID_INPUT');
  });
});

describe('archiveEntry and prep lines (laws.easy.attachToEntryId)', () => {
  /** h3 (on e3 08:00) prepares under e2 07:30; hR is retired with the same prep entry. */
  const prepped = (extra: Parameters<typeof makeHabit>[0][] = []) => {
    const base = scorecard();
    return makeData({
      entries: Object.values(base.entries),
      habits: [
        makeHabit({ id: 'h3', anchor: entryRef('e3'), laws: { easy: { prep: 'Để giày cạnh cửa', attachToEntryId: 'e2' } } }),
        makeHabit({
          id: 'hR',
          anchor: entryRef('e3'),
          lifecycle: 'retired',
          laws: { easy: { prep: 'Cũ', attachToEntryId: 'e2' } },
        }),
        ...extra.map(makeHabit),
      ],
    });
  };

  it('moves the prep to the entry just before the archived one', () => {
    const a = run(archiveEntry, prepped(), { id: 'e2' });
    expect(habitIn(a, 'h3').laws.easy).toEqual({ prep: 'Để giày cạnh cửa', attachToEntryId: 'e1' });
    expect(habitIn(a, 'h3').tasks).toEqual([]);
    expect(habitIn(a, 'h3').updatedAt).toBe(NOW_ISO);
    // Retired habits are history and stay as they were.
    expect(habitIn(a, 'hR').laws.easy?.attachToEntryId).toBe('e2');
  });

  it('follows the re-anchor target when it is an entry earlier than the habit', () => {
    const data = prepped([{ id: 'd2', anchor: entryRef('e2') }]);
    const a = run(archiveEntry, data, { id: 'e2', reanchorTo: entryRef('wake') });
    expect(habitIn(a, 'd2').anchor).toEqual(entryRef('wake'));
    expect(habitIn(a, 'h3').laws.easy?.attachToEntryId).toBe('wake');
  });

  it('never moves the prep to or after the habit itself, falling back to the entry before', () => {
    // e3 is the habit's own anchor: a prep there would no longer come first.
    const data = prepped([{ id: 'd2', anchor: entryRef('e2') }]);
    const a = run(archiveEntry, data, { id: 'e2', reanchorTo: entryRef('e3') });
    expect(habitIn(a, 'h3').laws.easy?.attachToEntryId).toBe('e1');
  });

  it('turns the prep into a one-time task when no earlier entry is left', () => {
    // The prep hangs off e1, the first entry after wake, and the habit hangs off the wake bookend.
    const base = scorecard();
    const data = makeData({
      entries: Object.values(base.entries),
      habits: [makeHabit({ id: 'hw', anchor: entryRef('wake'), laws: { easy: { prep: 'Rót nước', attachToEntryId: 'e1' } } })],
    });
    const a = run(archiveEntry, data, { id: 'e1' });
    const h = habitIn(a, 'hw');
    expect(h.laws.easy).toEqual({ prep: 'Rót nước', taskId: 'id-1' });
    expect(h.tasks).toEqual([{ id: 'id-1', text: 'Rót nước', lever: 'easy', createdAt: NOW_ISO }]);
  });

  it('keeps every lever of the habit editable afterwards', () => {
    const a = run(archiveEntry, prepped(), { id: 'e2' });
    const laws = { ...habitIn(a, 'h3').laws, motive: 'đi nhẹ nhàng' };
    expect(codeOf(() => run(updateHabit, a, { id: 'h3', patch: { laws } }))).toBe('ok');
  });
});

describe('updateHabit icon', () => {
  const data = () => makeData({ entries: Object.values(scorecard().entries), habits: [makeHabit({ id: 'h1', anchor: entryRef('e1') })] });

  it('sets an icon or the plain square, and clears it with undefined', () => {
    const a = run(updateHabit, data(), { id: 'h1', patch: { icon: 'book' } });
    expect(habitIn(a, 'h1').icon).toBe('book');
    expect(habitIn(run(updateHabit, a, { id: 'h1', patch: { icon: 'dot' } }), 'h1').icon).toBe('dot');
    expect('icon' in habitIn(run(updateHabit, a, { id: 'h1', patch: { icon: undefined } }), 'h1')).toBe(false);
  });

  it('refuses a value it does not know', () => {
    expect(codeOf(() => run(updateHabit, data(), { id: 'h1', patch: { icon: 'rocket' as never } }))).toBe('INVALID_INPUT');
  });
});

describe('updateHabit with a prep entry that is gone', () => {
  /** Data broken before archiveEntry moved preps: h3's prep still points at the archived e2. */
  const stale = () => {
    const base = scorecard();
    return makeData({
      entries: [...Object.values(base.entries).filter((e) => e.id !== 'e2'), makeEntry({ id: 'e2', order: 3000, archivedAt: NOW_ISO })],
      habits: [makeHabit({ id: 'h3', anchor: entryRef('e3'), laws: { easy: { prep: 'Để giày cạnh cửa', attachToEntryId: 'e2' } } })],
    });
  };

  it('accepts a laws patch that keeps the stored id, turning the prep into a task', () => {
    const laws = { ...habitIn(stale(), 'h3').laws, satisfying: { reward: 'Gạch một dòng' } };
    const a = run(updateHabit, stale(), { id: 'h3', patch: { laws } });
    expect(habitIn(a, 'h3').laws).toEqual({
      easy: { prep: 'Để giày cạnh cửa', taskId: 'id-1' },
      satisfying: { reward: 'Gạch một dòng' },
    });
    expect(habitIn(a, 'h3').tasks).toEqual([{ id: 'id-1', text: 'Để giày cạnh cửa', lever: 'easy', createdAt: NOW_ISO }]);
  });

  it('keeps the prep where archiveEntry moved it when the caller sends laws read before the delete', () => {
    // The habit sheet still holds the laws with e2; archiveEntry has moved the prep to e1.
    const before = scorecard();
    const data = makeData({
      entries: Object.values(before.entries),
      habits: [makeHabit({ id: 'h3', anchor: entryRef('e3'), laws: { easy: { prep: 'Để giày cạnh cửa', attachToEntryId: 'e2' } } })],
    });
    const oldLaws = habitIn(data, 'h3').laws;
    const after = run(archiveEntry, data, { id: 'e2' });
    const a = run(updateHabit, after, { id: 'h3', patch: { laws: { ...oldLaws, motive: 'đi nhẹ nhàng' } } });
    expect(habitIn(a, 'h3').laws).toEqual({ motive: 'đi nhẹ nhàng', easy: { prep: 'Để giày cạnh cửa', attachToEntryId: 'e1' } });
    expect(habitIn(a, 'h3').tasks).toEqual([]);
  });

  it('turns a prep sent with a deleted entry into a task, and rejects an unknown entry id', () => {
    const data = { ...stale(), habits: { h3: makeHabit({ id: 'h3', anchor: entryRef('e3') }) } };
    const archived = { laws: { easy: { prep: 'Để giày', attachToEntryId: 'e2' } } };
    expect(habitIn(run(updateHabit, data, { id: 'h3', patch: archived }), 'h3').laws).toEqual({
      easy: { prep: 'Để giày', taskId: 'id-1' },
    });
    const unknown = { laws: { easy: { prep: 'Để giày', attachToEntryId: 'nope' } } };
    expect(codeOf(() => run(updateHabit, data, { id: 'h3', patch: unknown }))).toBe('INVALID_INPUT');
    const live = { laws: { easy: { prep: 'x', attachToEntryId: 'e1' } } };
    expect(habitIn(run(updateHabit, data, { id: 'h3', patch: live }), 'h3').laws).toEqual(live.laws);
  });
});

describe('createHabitFromDraft with a prep entry deleted after it was chosen', () => {
  it('creates the habit and turns the prep into a one-time task', () => {
    const data = run(archiveEntry, scorecard(), { id: 'e2' });
    const draft = completeDraft({ anchor: entryRef('e3'), laws: { easy: { prep: 'Kẹp sẵn bút chì', attachToEntryId: 'e2' } } });
    const a = run(createHabitFromDraft, data, { draft, id: 'n' });
    expect(habitIn(a, 'n').laws.easy).toEqual({ prep: 'Kẹp sẵn bút chì', taskId: 'id-1' });
    expect(habitIn(a, 'n').tasks).toEqual([{ id: 'id-1', text: 'Kẹp sẵn bút chì', lever: 'easy', createdAt: NOW_ISO }]);
  });
});

describe('updateHabit and editCurrentLevel', () => {
  const data = () =>
    makeData({
      identities: [makeIdentity({ id: 'ident' }), makeIdentity({ id: 'i2', statement: 'giữ sức khỏe' }), makeIdentity({ id: 'old', archivedAt: NOW_ISO })],
      habits: [makeHabit({ id: 'h', timeMin: hm(8) })],
    });

  it('patches fields and resets the time to the anchor', () => {
    const a = run(updateHabit, data(), { id: 'h', patch: { identityId: 'i2', behavior: ' Đọc 30 phút ', location: 'sofa', timeMin: undefined } });
    expect(habitIn(a, 'h')).toMatchObject({ identityId: 'i2', behavior: 'Đọc 30 phút', location: 'sofa' });
    expect('timeMin' in habitIn(a, 'h')).toBe(false);
    expect(codeOf(() => run(updateHabit, data(), { id: 'h', patch: { location: '' } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateHabit, data(), { id: 'h', patch: { identityId: 'old' } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateHabit, data(), { id: 'h', patch: { identityId: 'nope' } }))).toBe('NOT_FOUND');
  });

  it('replaces laws wholesale and creates tasks for newly set levers', () => {
    const a = run(updateHabit, data(), { id: 'h', patch: { laws: { obvious: { cue: 'Để sách trên gối' } } } });
    expect(habitIn(a, 'h').laws).toEqual({ obvious: { cue: 'Để sách trên gối', taskId: 'id-1' } });
    expect(habitIn(a, 'h').tasks).toEqual([{ id: 'id-1', text: 'Để sách trên gối', lever: 'obvious', createdAt: NOW_ISO }]);
    const b = run(updateHabit, a, { id: 'h', patch: { laws: { motive: 'thư thả' } } });
    expect(habitIn(b, 'h').laws).toEqual({ motive: 'thư thả' });
    expect(habitIn(b, 'h').tasks).toEqual([]);
  });

  it('editCurrentLevel changes the text without a new level', () => {
    const a = run(editCurrentLevel, data(), { id: 'h', text: 'Mở sách ra' });
    expect(habitIn(a, 'h').levels).toEqual([{ from: back(60), text: 'Mở sách ra', reason: 'start' }]);
  });

  it('refuses to edit a retired habit', () => {
    const retired = run(retireHabit, data(), { id: 'h' });
    expect(codeOf(() => run(updateHabit, retired, { id: 'h', patch: { behavior: 'x' } }))).toBe('INVALID_INPUT');
  });
});

describe('logDay, clearDay and setSize', () => {
  const data = () => makeData({ habits: [makeHabit({ id: 'h', schedule: { kind: 'weekdays' } })] });

  it('logs within [today − backfillDays, today] only', () => {
    expect(codeOf(() => run(logDay, data(), { habitId: 'h', date: TODAY, status: 'done' }))).toBe('ok');
    expect(codeOf(() => run(logDay, data(), { habitId: 'h', date: back(7), status: 'missed' }))).toBe('ok');
    expect(codeOf(() => run(logDay, data(), { habitId: 'h', date: back(8), status: 'done' }))).toBe('DATE_NOT_LOGGABLE');
    expect(codeOf(() => run(logDay, data(), { habitId: 'h', date: back(-1), status: 'done' }))).toBe('DATE_NOT_LOGGABLE');
    expect(codeOf(() => run(logDay, data(), { habitId: 'h', date: '22/10/2026', status: 'done' }))).toBe('DATE_NOT_LOGGABLE');
    const short = { ...data(), settings: { ...data().settings, backfillDays: 1 } };
    expect(codeOf(() => run(logDay, short, { habitId: 'h', date: back(2), status: 'done' }))).toBe('DATE_NOT_LOGGABLE');
    expect(codeOf(() => run(logDay, data(), { habitId: 'nope', date: TODAY, status: 'done' }))).toBe('NOT_FOUND');
  });

  it('stamps loggedAt and tzOffsetMin, applies defaults and replaces an earlier check-in', () => {
    const ctx = makeCtx({ now: '2026-10-22T05:00:00.000Z', tzOffsetMin: -240 });
    const a = run(logDay, data(), { habitId: 'h', date: back(1), status: 'done' }, ctx);
    expect(a.checkIns[`h|${back(1)}`]).toEqual({
      habitId: 'h',
      date: back(1),
      status: 'done',
      size: 'twoMinute',
      loggedAt: '2026-10-22T05:00:00.000Z',
      tzOffsetMin: -240,
    });
    const b = run(logDay, a, { habitId: 'h', date: back(1), status: 'skipped' }, makeCtx());
    expect(b.checkIns[`h|${back(1)}`]).toEqual({
      habitId: 'h',
      date: back(1),
      status: 'skipped',
      reason: 'other',
      loggedAt: NOW_ISO,
      tzOffsetMin: 420,
    });
    expect(Object.keys(b.checkIns)).toHaveLength(1);
    const c = run(logDay, b, { habitId: 'h', date: back(1), status: 'missed', size: 'more' });
    expect(c.checkIns[`h|${back(1)}`]?.status).toBe('missed');
  });

  it('allows a bonus rep on an unscheduled day', () => {
    const saturday = '2026-10-24';
    const a = run(logDay, data(), { habitId: 'h', date: saturday, status: 'done', size: 'more' }, makeCtx({ today: saturday }));
    expect(a.checkIns[`h|${saturday}`]).toMatchObject({ status: 'done', size: 'more' });
  });

  it('refuses retired habits', () => {
    const retired = run(retireHabit, data(), { id: 'h' });
    expect(codeOf(() => run(logDay, retired, { habitId: 'h', date: TODAY, status: 'done' }))).toBe('INVALID_INPUT');
  });

  it('clearDay removes the check-in; setSize changes only done check-ins', () => {
    const a = run(logDay, data(), { habitId: 'h', date: TODAY, status: 'done' });
    const more = run(setSize, a, { habitId: 'h', date: TODAY, size: 'more' });
    expect(more.checkIns[`h|${TODAY}`]).toMatchObject({ size: 'more', loggedAt: NOW_ISO });
    expect(setSize(more, { habitId: 'h', date: TODAY, size: 'more' }, makeCtx())).toBe(more);
    expect(codeOf(() => run(setSize, data(), { habitId: 'h', date: TODAY, size: 'more' }))).toBe('INVALID_INPUT');
    const cleared = run(clearDay, more, { habitId: 'h', date: TODAY });
    expect(cleared.checkIns).toEqual({});
    expect(clearDay(cleared, { habitId: 'h', date: TODAY }, makeCtx())).toBe(cleared);
    expect(codeOf(() => run(clearDay, more, { habitId: 'h', date: back(9) }))).toBe('DATE_NOT_LOGGABLE');
  });
});

describe('levels and schedules', () => {
  it('shrink and level-up append a level from today', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', twoMinute: 'Đọc 1 trang' })] });
    const shrunk = run(shrinkHabit, data, { id: 'h', text: 'Mở sách' });
    expect(habitIn(shrunk, 'h').levels).toEqual([
      { from: back(60), text: 'Đọc 1 trang', reason: 'start' },
      { from: TODAY, text: 'Mở sách', reason: 'shrink' },
    ]);
    const later = run(levelUpHabit, shrunk, { id: 'h', text: 'Đọc 2 trang' }, makeCtx({ today: back(-30) }));
    expect(habitIn(later, 'h').levels.at(-1)).toEqual({ from: back(-30), text: 'Đọc 2 trang', reason: 'upgrade' });
    expect(habitIn(later, 'h').levels).toHaveLength(3);
  });

  it('a same-day repeat replaces the last level', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', twoMinute: 'Đọc 1 trang' })] });
    const once = run(shrinkHabit, data, { id: 'h', text: 'Mở sách' });
    const twice = run(shrinkHabit, once, { id: 'h', text: 'Lấy sách ra' });
    expect(habitIn(twice, 'h').levels).toEqual([
      { from: back(60), text: 'Đọc 1 trang', reason: 'start' },
      { from: TODAY, text: 'Lấy sách ra', reason: 'shrink' },
    ]);
  });

  it('shrinking a habit that starts tomorrow rewrites its start level', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', startDate: back(-1), twoMinute: 'Đọc 1 trang' })] });
    const a = run(shrinkHabit, data, { id: 'h', text: 'Mở sách' });
    expect(habitIn(a, 'h').levels).toEqual([{ from: back(-1), text: 'Mở sách', reason: 'start' }]);
  });

  it('changeSchedule appends from today, replaces a same-day change and ignores no-ops', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h' })] });
    expect(changeSchedule(data, { id: 'h', schedule: { kind: 'custom', days: [0, 1, 2, 3, 4, 5, 6] } }, makeCtx())).toBe(data);
    const a = run(changeSchedule, data, { id: 'h', schedule: { kind: 'weekdays' } });
    expect(habitIn(a, 'h').schedules).toEqual([
      { from: back(60), value: { kind: 'daily' } },
      { from: TODAY, value: { kind: 'weekdays' } },
    ]);
    const b = run(changeSchedule, a, { id: 'h', schedule: { kind: 'custom', days: [1, 3, 5] } });
    expect(habitIn(b, 'h').schedules.at(-1)).toEqual({ from: TODAY, value: { kind: 'custom', days: [1, 3, 5] } });
    expect(habitIn(b, 'h').schedules).toHaveLength(2);
    const back2 = run(changeSchedule, b, { id: 'h', schedule: { kind: 'daily' } });
    expect(habitIn(back2, 'h').schedules).toEqual([{ from: back(60), value: { kind: 'daily' } }]);
    expect(codeOf(() => run(changeSchedule, data, { id: 'h', schedule: { kind: 'custom', days: [9 as never] } }))).toBe('INVALID_INPUT');
  });
});

describe('reanchorHabit', () => {
  const data = () =>
    makeData({
      entries: Object.values(scorecard().entries),
      habits: [
        makeHabit({ id: 'p', anchor: entryRef('e1'), stackOrder: 1 }),
        makeHabit({ id: 'c', anchor: habitRef('p'), stackOrder: 1 }),
        makeHabit({ id: 'x', anchor: entryRef('e2'), stackOrder: 4 }),
        makeHabit({ id: 'young', anchor: entryRef('e3'), startDate: back(2) }),
      ],
      checkIns: [...doneRange('c', back(30), back(1)), ...doneRange('x', back(30), back(1))],
    });

  it('moves the habit with its stack after the target children', () => {
    const a = run(reanchorHabit, data(), { id: 'p', anchor: entryRef('e2') });
    expect(habitIn(a, 'p')).toMatchObject({ anchor: entryRef('e2'), stackOrder: 5 });
    expect(stack(a)).toEqual(['wake', 'e1', 'e2 x p c', 'e3 young', 'sleep']);
    expect(reanchorHabit(a, { id: 'p', anchor: entryRef('e2') }, makeCtx())).toBe(a);
  });

  it('rejects cycles and ineligible anchors', () => {
    expect(codeOf(() => run(reanchorHabit, data(), { id: 'p', anchor: habitRef('c') }))).toBe('ANCHOR_CYCLE');
    expect(codeOf(() => run(reanchorHabit, data(), { id: 'p', anchor: habitRef('p') }))).toBe('ANCHOR_CYCLE');
    expect(codeOf(() => run(reanchorHabit, data(), { id: 'p', anchor: habitRef('young') }))).toBe('ANCHOR_NOT_ELIGIBLE');
    expect(codeOf(() => run(reanchorHabit, data(), { id: 'p', anchor: entryRef('sleep') }))).toBe('ANCHOR_NOT_ELIGIBLE');
    expect(codeOf(() => run(reanchorHabit, data(), { id: 'p', anchor: entryRef('nope') }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(reanchorHabit, data(), { id: 'young', anchor: habitRef('x') }))).toBe('ok');
  });
});

describe('pause, resume and retire', () => {
  it('pause opens an interval from today and resume closes it (to is exclusive)', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h' })] });
    const paused = run(pauseHabit, data, { id: 'h' }, makeCtx({ today: back(5) }));
    expect(habitIn(paused, 'h')).toMatchObject({ lifecycle: 'paused', pauses: [{ from: back(5) }] });
    expect(pauseHabit(paused, { id: 'h' }, makeCtx())).toBe(paused);
    const resumed = run(resumeHabit, paused, { id: 'h' });
    const h = habitIn(resumed, 'h');
    expect(h).toMatchObject({ lifecycle: 'active', pauses: [{ from: back(5), to: TODAY }] });
    expect(isPaused(h, back(1))).toBe(true);
    expect(isPaused(h, TODAY)).toBe(false);
    expect(resumeHabit(resumed, { id: 'h' }, makeCtx())).toBe(resumed);
  });

  it('a pause and resume on the same day leaves no empty interval; pausing again that day reopens', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', pauses: [{ from: back(9), to: back(3) }] })] });
    const sameDay = run(resumeHabit, run(pauseHabit, data, { id: 'h' }), { id: 'h' });
    expect(habitIn(sameDay, 'h').pauses).toEqual([{ from: back(9), to: back(3) }]);
    const resumedToday = run(resumeHabit, run(pauseHabit, data, { id: 'h' }, makeCtx({ today: back(2) })), { id: 'h' });
    const reopened = run(pauseHabit, resumedToday, { id: 'h' });
    expect(habitIn(reopened, 'h').pauses).toEqual([{ from: back(9), to: back(3) }, { from: back(2) }]);
  });

  it('retire lifts direct children to its own anchor, after its siblings', () => {
    const data = makeData({
      entries: Object.values(scorecard().entries),
      habits: [
        makeHabit({ id: 'mid', anchor: entryRef('e1'), stackOrder: 1 }),
        makeHabit({ id: 'sib', anchor: entryRef('e1'), stackOrder: 2 }),
        makeHabit({ id: 'k1', anchor: habitRef('mid'), stackOrder: 2 }),
        makeHabit({ id: 'k2', anchor: habitRef('mid'), stackOrder: 1 }),
        makeHabit({ id: 'g', anchor: habitRef('k1'), stackOrder: 1 }),
      ],
      checkIns: doneRange('mid', back(5), back(1)),
    });
    const a = run(retireHabit, data, { id: 'mid' });
    expect(habitIn(a, 'mid')).toMatchObject({ lifecycle: 'retired', retiredAt: NOW_ISO });
    expect(habitIn(a, 'k2')).toMatchObject({ anchor: entryRef('e1'), stackOrder: 3 });
    expect(habitIn(a, 'k1')).toMatchObject({ anchor: entryRef('e1'), stackOrder: 4 });
    expect(habitIn(a, 'g').anchor).toEqual(habitRef('k1'));
    expect(stack(a)[1]).toBe('e1 sib k2 k1 g');
    expect(Object.keys(a.checkIns)).toHaveLength(5);
    expect(retireHabit(a, { id: 'mid' }, makeCtx())).toBe(a);
  });
});

describe('one-time tasks and flags', () => {
  it('adds, completes and reopens a task', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h' })] });
    const a = run(addTask, data, { habitId: 'h', text: ' Mua thảm ', lever: 'easy', id: 't' });
    expect(habitIn(a, 'h').tasks).toEqual([{ id: 't', text: 'Mua thảm', lever: 'easy', createdAt: NOW_ISO }]);
    const done = run(completeTask, a, { habitId: 'h', taskId: 't' });
    expect(habitIn(done, 'h').tasks[0]?.doneAt).toBe(NOW_ISO);
    expect(completeTask(done, { habitId: 'h', taskId: 't' }, makeCtx())).toBe(done);
    const reopened = run(uncompleteTask, done, { habitId: 'h', taskId: 't' });
    expect(habitIn(reopened, 'h').tasks[0]?.doneAt).toBeUndefined();
    expect(codeOf(() => run(completeTask, a, { habitId: 'h', taskId: 'nope' }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(addTask, a, { habitId: 'h', text: '', lever: 'easy' }))).toBe('INVALID_INPUT');
  });

  it('ackRhythm records today for the habit', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h' })] });
    expect(run(ackRhythm, data, { habitId: 'h' }).progress.rhythmAck).toEqual({ h: TODAY });
    expect(codeOf(() => run(ackRhythm, data, { habitId: 'nope' }))).toBe('NOT_FOUND');
  });

  it('updateSettings validates and merges', () => {
    const data = makeData();
    const a = run(updateSettings, data, { dayStartMin: hm(5), handedness: 'left', backfillDays: 3, theme: undefined });
    expect(a.settings).toMatchObject({ dayStartMin: hm(5), handedness: 'left', backfillDays: 3, theme: 'system' });
    expect(codeOf(() => run(updateSettings, data, { dayStartMin: 1440 }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateSettings, data, { backfillDays: -1 }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateSettings, data, { anchorThreshold: { window: 5, minDone: 6 } }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(updateSettings, data, { theme: 'pink' as never }))).toBe('INVALID_INPUT');
  });
});

describe('v1.1 exports', () => {
  it('re-exports every break-plan command from breakCommands.ts', async () => {
    const C = await import('./commands');
    const B = await import('./breakCommands');
    const names = [
      'createBreakPlan',
      'updateBreakPlan',
      'addPlanTask',
      'completePlanTask',
      'uncompletePlanTask',
      'removePlanTask',
      'logAvoided',
      'unlogAvoided',
      'logSlip',
      'clearSlip',
      'ackSlipCheck',
      'recordPlanReview',
      'snoozePlanReview',
      'endBreakPlan',
    ] as const;
    for (const name of names) {
      expect(typeof C[name]).toBe('function');
      expect(C[name]).toBe(B[name]);
    }
    expect(typeof C.moveChildren).toBe('function');
    expect(typeof C.appendUnder).toBe('function');
  });

  it('archiveEntry without a plan leaves breakPlans untouched', () => {
    const data = scorecard();
    expect(archiveEntry(data, { id: 'e3' }, makeCtx()).breakPlans).toBe(data.breakPlans);
  });
});

describe('text length', () => {
  /** `tag`, then more than MAX_TEXT emoji, between spaces: what a paste past an input's cap could send. */
  const long = (tag: string) => `  ${tag}${'😀'.repeat(MAX_TEXT)}  `;
  /** The same text as stored: trimmed and cut after MAX_TEXT code points, never inside an emoji. */
  const cut = (tag: string) => `${tag}${'😀'.repeat(MAX_TEXT - Array.from(tag).length)}`;

  it('addEntry, updateEntry and rateEntry cut a label, place or note to MAX_TEXT code points', () => {
    const a = run(addEntry, scorecard(), { id: 'n', label: long('l'), location: long('p') });
    expect(entryIn(a, 'n')).toMatchObject({ label: cut('l'), location: cut('p') });
    const b = run(updateEntry, a, { id: 'n', patch: { label: long('L'), location: long('P'), ratingNote: long('N') } });
    expect(entryIn(b, 'n')).toMatchObject({ label: cut('L'), location: cut('P'), ratingNote: cut('N') });
    expect(entryIn(run(rateEntry, b, { id: 'n', rating: '+', note: long('R') }), 'n').ratingNote).toBe(cut('R'));
    // Text that fits is stored as before: trimmed.
    expect(entryIn(run(updateEntry, b, { id: 'n', patch: { label: ` ${'x'.repeat(MAX_TEXT)} ` } }), 'n').label).toBe('x'.repeat(MAX_TEXT));
  });

  it('upsertIdentity cuts the statement and the desired outcome, and finds the identity by the cut statement', () => {
    const a = run(upsertIdentity, makeData(), { id: 'i', statement: long('s'), desiredOutcome: long('o') });
    expect(a.identities.i).toMatchObject({ statement: cut('s'), desiredOutcome: cut('o') });
    // The same long statement again updates that identity instead of adding one.
    const b = run(upsertIdentity, a, { statement: `${long('s')}tail`, desiredOutcome: 'đọc 12 cuốn' });
    expect(Object.keys(b.identities)).toEqual(['ident', 'i']);
    expect(b.identities.i?.desiredOutcome).toBe('đọc 12 cuốn');
  });

  it('createHabitFromDraft cuts every text of the draft, its lever texts and the tasks made from them', () => {
    const draft = completeDraft({
      identity: { statement: long('s'), desiredOutcome: long('o') },
      behavior: long('b'),
      twoMinute: long('t'),
      location: long('p'),
      laws: {
        motive: long('m'),
        obvious: { cue: long('c') },
        attractive: { kind: 'bundle', wanted: long('w') },
        easy: { prep: long('e') },
        satisfying: { reward: long('r') },
      },
    });
    const a = run(createHabitFromDraft, makeData(), { draft, id: 'h' });
    const h = habitIn(a, 'h');
    expect(h).toMatchObject({ behavior: cut('b'), location: cut('p'), levels: [{ text: cut('t') }] });
    expect(h.laws).toMatchObject({
      motive: cut('m'),
      obvious: { cue: cut('c') },
      attractive: { kind: 'bundle', wanted: cut('w') },
      easy: { prep: cut('e') },
      satisfying: { reward: cut('r') },
    });
    expect(h.tasks.map((t) => t.text)).toEqual([cut('c'), cut('e')]);
    expect(a.identities[h.identityId]).toMatchObject({ statement: cut('s'), desiredOutcome: cut('o') });
    const reframe = completeDraft({ laws: { attractive: { kind: 'reframe', text: long('f') } } });
    expect(habitIn(run(createHabitFromDraft, makeData(), { draft: reframe, id: 'h' }), 'h').laws.attractive).toEqual({ kind: 'reframe', text: cut('f') });
  });

  it('updateHabit, editCurrentLevel, shrinkHabit, levelUpHabit and addTask cut their texts', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h' })] });
    const a = run(updateHabit, data, { id: 'h', patch: { behavior: long('b'), location: long('p'), laws: { obvious: { cue: long('c') }, motive: long('m') } } });
    expect(habitIn(a, 'h')).toMatchObject({ behavior: cut('b'), location: cut('p'), laws: { obvious: { cue: cut('c') }, motive: cut('m') } });
    expect(habitIn(a, 'h').tasks.map((t) => t.text)).toEqual([cut('c')]);
    expect(habitIn(run(editCurrentLevel, data, { id: 'h', text: long('t') }), 'h').levels.at(-1)?.text).toBe(cut('t'));
    expect(habitIn(run(shrinkHabit, data, { id: 'h', text: long('s') }), 'h').levels.at(-1)?.text).toBe(cut('s'));
    expect(habitIn(run(levelUpHabit, data, { id: 'h', text: long('u') }), 'h').levels.at(-1)?.text).toBe(cut('u'));
    const task = run(addTask, data, { habitId: 'h', text: long('k'), lever: 'easy', id: 'k' });
    expect(habitIn(task, 'h').tasks.find((t) => t.id === 'k')?.text).toBe(cut('k'));
  });
});

describe('purity', () => {
  it('never mutates its input and keeps rev/updatedAt for the store', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h' })], checkIns: [checkIn('h', back(1), 'done')] });
    const before = JSON.stringify(data);
    const out = logDay(deepFreeze(data), { habitId: 'h', date: TODAY, status: 'done' }, makeCtx());
    expect(JSON.stringify(data)).toBe(before);
    expect(out).not.toBe(data);
    expect(out.rev).toBe(data.rev);
    expect(out.updatedAt).toBe(data.updatedAt);
  });
});
