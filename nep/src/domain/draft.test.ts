import { describe, expect, it } from 'vitest';
import {
  canCommit,
  draftForReanchor,
  draftStartDate,
  draftStatement,
  draftToHabit,
  dropStalePrep,
  newDraft,
  oneAtATimeNudge,
  syncLeverTasks,
  validateStep,
  visibleSteps,
} from './draft';
import { isDomainError } from './errors';
import {
  NOW_ISO,
  TODAY,
  back,
  completeDraft,
  doneRange,
  entryRef,
  habitRef,
  hm,
  makeCtx,
  makeData,
  makeDraft,
  makeEntry,
  makeHabit,
  makeIdentity,
  makePlan,
  sleep,
  wake,
} from './testFactories';
import type { AppData, HabitDraft } from './types';

const two = [makeIdentity({ id: 'i1', order: 1 }), makeIdentity({ id: 'i2', order: 2, statement: 'giữ sức khỏe' })];

function codeOf(f: () => unknown): string {
  try {
    f();
    return 'ok';
  } catch (e) {
    return isDomainError(e) ? e.code : String(e);
  }
}

describe('newDraft', () => {
  it('preselects the only active identity and prefills from an entry anchor', () => {
    const data = makeData({
      entries: [wake(), makeEntry({ id: 'wd', order: 2000, location: ' văn phòng ', schedule: { kind: 'weekdays' } }), sleep()],
      identities: [makeIdentity({ id: 'only' }), makeIdentity({ id: 'old', archivedAt: NOW_ISO })],
    });
    expect(newDraft(data, { anchor: entryRef('wd') }, NOW_ISO)).toEqual({
      mode: 'create',
      anchor: entryRef('wd'),
      identity: { existingId: 'only' },
      schedule: { kind: 'weekdays' },
      location: 'văn phòng',
      laws: {},
      dismissed: [],
      startedAt: NOW_ISO,
    });
  });

  it('defaults to daily, leaves the identity open with several, and honours an explicit identity', () => {
    const data = makeData({ identities: two });
    expect(newDraft(data, {}, NOW_ISO)).toEqual({ mode: 'create', schedule: { kind: 'daily' }, laws: {}, dismissed: [], startedAt: NOW_ISO });
    expect(newDraft(data, { identity: { existingId: 'i2' } }, NOW_ISO).identity).toEqual({ existingId: 'i2' });
  });

  it('prefills from a habit anchor: its latest schedule and its own location', () => {
    const data = makeData({
      habits: [
        makeHabit({
          id: 'h',
          location: 'phòng khách',
          schedules: [
            { from: back(60), value: { kind: 'daily' } },
            { from: back(5), value: { kind: 'weekends' } },
          ],
        }),
      ],
    });
    expect(newDraft(data, { anchor: habitRef('h') }, NOW_ISO)).toMatchObject({
      schedule: { kind: 'weekends' },
      location: 'phòng khách',
    });
  });
});

describe('draftForReanchor', () => {
  it('seeds a reanchor draft from the habit as it is today', () => {
    const h = makeHabit({
      id: 'h',
      anchor: entryRef('e1'),
      timeMin: hm(7, 30),
      levels: [
        { from: back(60), text: 'Đọc 1 trang', reason: 'start' },
        { from: back(3), text: 'Mở sách', reason: 'shrink' },
      ],
    });
    const draft = draftForReanchor(makeData({ habits: [h] }), 'h', TODAY, NOW_ISO);
    expect(draft).toEqual({
      mode: 'reanchor',
      reanchorHabitId: 'h',
      anchor: entryRef('e1'),
      identity: { existingId: 'ident' },
      behavior: 'Đọc sách 20 phút',
      schedule: { kind: 'daily' },
      twoMinute: 'Mở sách',
      location: 'bàn ăn',
      timeMin: hm(7, 30),
      laws: {},
      dismissed: [],
      startedAt: NOW_ISO,
    });
    expect(codeOf(() => draftForReanchor(makeData(), 'nope', TODAY, NOW_ISO))).toBe('NOT_FOUND');
  });
});

describe('visibleSteps', () => {
  it('skips the identity step only when exactly one active identity is preselected', () => {
    const one = makeData();
    expect(visibleSteps(makeDraft({ identity: { existingId: 'ident' } }), one)).toEqual(['behavior', 'tiny', 'anchor', 'review']);
    expect(visibleSteps(makeDraft(), one)).toEqual(['identity', 'behavior', 'tiny', 'anchor', 'review']);
    expect(visibleSteps(makeDraft({ identity: { statement: 'đọc sách' } }), one)).toHaveLength(5);
    const several = makeData({ identities: two });
    expect(visibleSteps(makeDraft({ identity: { existingId: 'i1' } }), several)).toHaveLength(5);
    expect(visibleSteps(makeDraft(), makeData({ identities: [] }))).toHaveLength(5);
  });

  it('shows only the anchor step when re-anchoring', () => {
    expect(visibleSteps(makeDraft({ mode: 'reanchor', reanchorHabitId: 'h' }), makeData())).toEqual(['anchor']);
  });
});

describe('newDraft for a replacement habit (SPEC §13.4 hand-off)', () => {
  /** e1 (cue, anchor of the replacement) then minus (−) with plan p under identity i2. */
  const withPlan = (over: Parameters<typeof makePlan>[0] = { id: 'p' }) =>
    makeData({
      entries: [
        wake(),
        makeEntry({ id: 'e1', order: 2000, label: 'Ăn tối', location: 'bàn ăn' }),
        makeEntry({ id: 'minus', order: 3000, label: 'Xem YouTube trên sofa', rating: '-' }),
        sleep(),
      ],
      identities: two,
      plans: [makePlan({ entryId: 'minus', identityId: 'i2', ...over })],
    });

  it("carries breakPlanId into the draft and presets the plan's identity", () => {
    expect(newDraft(withPlan(), { anchor: entryRef('e1'), breakPlanId: 'p' }, NOW_ISO)).toEqual({
      mode: 'create',
      anchor: entryRef('e1'),
      identity: { existingId: 'i2' },
      schedule: { kind: 'daily' },
      location: 'bàn ăn',
      laws: {},
      dismissed: [],
      breakPlanId: 'p',
      startedAt: NOW_ISO,
    });
  });

  it('an explicit identity wins over the plan identity', () => {
    const d = newDraft(withPlan(), { breakPlanId: 'p', identity: { existingId: 'i1' } }, NOW_ISO);
    expect(d.identity).toEqual({ existingId: 'i1' });
  });

  it('presets nothing for a plan without an identity, an archived identity, an ended plan or an unknown id', () => {
    const archived: AppData = {
      ...withPlan(),
      identities: {
        i1: makeIdentity({ id: 'i1' }),
        i2: makeIdentity({ id: 'i2', order: 2, statement: 'giữ sức khỏe', archivedAt: NOW_ISO }),
      },
    };
    const cases: [AppData, string][] = [
      [withPlan({ id: 'p', identityId: undefined }), 'p'],
      [archived, 'p'],
      [withPlan({ id: 'p', status: 'ended', endedAt: NOW_ISO, reviewOn: undefined }), 'p'],
      [withPlan(), 'nope'],
    ];
    for (const [data, breakPlanId] of cases) {
      const d = newDraft(data, { breakPlanId }, NOW_ISO);
      // With i2 archived, i1 is the only active identity, so the v1 rule preselects it.
      if (data === archived) expect(d.identity).toEqual({ existingId: 'i1' });
      else expect(d).not.toHaveProperty('identity');
      expect(d.breakPlanId).toBe(breakPlanId);
    }
  });

  it('without breakPlanId the draft has none', () => {
    expect(newDraft(withPlan(), {}, NOW_ISO)).not.toHaveProperty('breakPlanId');
  });

  it('an entry with a live plan never counts as the chosen anchor; once the plan ends it does', () => {
    const draft = completeDraft({ anchor: entryRef('minus'), identity: { existingId: 'i1' } });
    expect(validateStep('anchor', draft, withPlan(), TODAY)).toMatchObject({ ok: false, missing: 'anchor' });
    expect(validateStep('review', draft, withPlan(), TODAY)).toMatchObject({ ok: false, missing: 'anchor' });
    const ended = withPlan({ id: 'p', status: 'ended', endedAt: NOW_ISO, reviewOn: undefined });
    expect(validateStep('anchor', draft, ended, TODAY)).toMatchObject({ ok: true });
  });
});

describe('validateStep: missing fields', () => {
  const data = makeData();
  const v = (step: Parameters<typeof validateStep>[0], draft: HabitDraft) => validateStep(step, draft, data, TODAY);

  it('identity', () => {
    expect(v('identity', makeDraft())).toEqual({ ok: false, missing: 'identity' });
    expect(v('identity', makeDraft({ identity: { statement: '   ' } }))).toEqual({ ok: false, missing: 'identity' });
    expect(v('identity', makeDraft({ identity: { existingId: 'gone' } }))).toEqual({ ok: false, missing: 'identity' });
    expect(v('identity', makeDraft({ identity: { existingId: 'ident' } }))).toEqual({ ok: true });
    expect(v('identity', makeDraft({ identity: { statement: 'chạy bộ' } }))).toEqual({ ok: true });
  });

  it('behavior and tiny', () => {
    expect(v('behavior', makeDraft({ behavior: ' ' }))).toEqual({ ok: false, missing: 'behavior' });
    expect(v('behavior', makeDraft({ behavior: 'Đọc sách' }))).toEqual({ ok: true });
    expect(v('tiny', makeDraft())).toEqual({ ok: false, missing: 'twoMinute' });
    expect(v('tiny', makeDraft({ twoMinute: 'Mở sách' }))).toEqual({ ok: true });
  });

  it('anchor: the anchor first, then the place', () => {
    expect(v('anchor', makeDraft({ location: 'bếp' }))).toMatchObject({ ok: false, missing: 'anchor' });
    expect(v('anchor', makeDraft({ anchor: entryRef('missing'), location: 'bếp' }))).toMatchObject({ missing: 'anchor' });
    expect(v('anchor', makeDraft({ anchor: entryRef('sleep'), location: 'bếp' }))).toMatchObject({ missing: 'anchor' });
    expect(v('anchor', makeDraft({ anchor: entryRef('e1') }))).toMatchObject({ ok: false, missing: 'location' });
    expect(v('anchor', makeDraft({ anchor: entryRef('e1'), location: 'bàn ăn' }))).toEqual({ ok: true });
  });

  it('review: the first gap in the whole draft', () => {
    expect(v('review', completeDraft())).toEqual({ ok: true });
    expect(v('review', completeDraft({ twoMinute: undefined }))).toEqual({ ok: false, missing: 'twoMinute' });
    expect(v('review', completeDraft({ identity: undefined, location: '' }))).toEqual({ ok: false, missing: 'identity' });
  });
});

describe('validateStep: warnings', () => {
  it('outcome on the identity and behavior steps', () => {
    const data = makeData();
    expect(validateStep('identity', makeDraft({ identity: { statement: 'giảm 5 kg' } }), data, TODAY)).toEqual({
      ok: true,
      warning: { code: 'outcome' },
    });
    expect(validateStep('behavior', makeDraft({ behavior: 'Giảm 5 kg trước Tết' }), data, TODAY).warning).toEqual({
      code: 'outcome',
    });
    expect(validateStep('behavior', makeDraft({ behavior: 'Chạy bộ 15 phút' }), data, TODAY).warning).toBeUndefined();
  });

  it('two-minute check on the tiny step, never shown again once kept', () => {
    const data = makeData();
    const long = makeDraft({ twoMinute: 'Chạy bộ 15 phút' });
    expect(validateStep('tiny', long, data, TODAY).warning).toEqual({ code: 'exceedsTwoMinutes' });
    expect(validateStep('tiny', { ...long, dismissed: ['exceedsTwoMinutes'] }, data, TODAY).warning).toBeUndefined();
    expect(validateStep('tiny', makeDraft({ twoMinute: 'Mang giày chạy' }), data, TODAY).warning).toBeUndefined();
  });

  it('anchor warnings in priority order: vague > frequency gap > chaining', () => {
    const data = makeData({
      entries: [wake(), makeEntry({ id: 'work', order: 2000, label: 'Giờ làm việc', schedule: { kind: 'weekdays' } }), sleep()],
      habits: [makeHabit({ id: 'tail', anchor: entryRef('work'), startDate: back(30), schedule: { kind: 'weekdays' } })],
      checkIns: doneRange('tail', back(30), back(1)),
    });
    const draft = makeDraft({ anchor: entryRef('work'), location: 'văn phòng', schedule: { kind: 'daily' } });
    const warn = (dismissed: string[]) => validateStep('anchor', { ...draft, dismissed }, data, TODAY).warning;
    expect(warn([])).toEqual({ code: 'vagueAnchor', label: 'Giờ làm việc' });
    expect(warn(['vagueAnchor'])).toEqual({ code: 'frequencyGap', days: [0, 6], anchorSchedule: { kind: 'weekdays' } });
    expect(warn(['vagueAnchor', 'frequencyGap'])).toMatchObject({ code: 'chaining', anchorLabel: 'Giờ làm việc' });
    expect(warn(['vagueAnchor', 'frequencyGap'])).toMatchObject({ tail: { id: 'tail' } });
    expect(warn(['vagueAnchor', 'frequencyGap', 'chaining'])).toBeUndefined();
    // Warnings never block the step.
    expect(validateStep('anchor', draft, data, TODAY).ok).toBe(true);
  });

  it('no chaining prompt when the tail is not consistent yet, or is the habit being re-anchored', () => {
    const data = makeData({
      habits: [
        makeHabit({ id: 'young', anchor: entryRef('e1'), startDate: back(2) }),
        makeHabit({ id: 'moving', anchor: entryRef('e1'), startDate: back(30), stackOrder: 2 }),
      ],
      checkIns: [...doneRange('young', back(2), back(1)), ...doneRange('moving', back(30), back(1))],
    });
    const create = makeDraft({ anchor: entryRef('e1'), location: 'bàn ăn' });
    expect(validateStep('anchor', create, data, TODAY).warning).toMatchObject({ code: 'chaining', tail: { id: 'moving' } });
    const reanchor = { ...create, mode: 'reanchor' as const, reanchorHabitId: 'moving' };
    expect(validateStep('anchor', reanchor, data, TODAY).warning).toBeUndefined();
  });

  it('reward conflict on review', () => {
    const data = makeData({ identities: [makeIdentity({ id: 'ident', statement: 'giữ sức khỏe' })] });
    const draft = completeDraft({ laws: { satisfying: { reward: 'Một cốc trà sữa' } } });
    expect(validateStep('review', draft, data, TODAY)).toEqual({ ok: true, warning: { code: 'rewardConflict' } });
    expect(validateStep('review', { ...draft, dismissed: ['rewardConflict'] }, data, TODAY)).toEqual({ ok: true });
  });
});

describe('canCommit', () => {
  it('needs identity, behavior, twoMinute, anchor, location and schedule', () => {
    expect(canCommit(completeDraft())).toBe(true);
    expect(canCommit(completeDraft({ identity: { statement: 'chạy bộ' } }))).toBe(true);
    for (const missing of ['identity', 'behavior', 'twoMinute', 'anchor', 'location', 'schedule'] as const) {
      expect(canCommit(completeDraft({ [missing]: undefined }))).toBe(false);
    }
    expect(canCommit(completeDraft({ location: '  ' }))).toBe(false);
    expect(canCommit(completeDraft({ identity: { statement: '' } }))).toBe(false);
  });
});

describe('draftToHabit', () => {
  it('builds the habit with start date, first level and schedule, and stacks it after siblings', () => {
    const data = makeData({
      habits: [
        makeHabit({ id: 's1', anchor: entryRef('e1'), stackOrder: 3 }),
        makeHabit({ id: 's2', anchor: entryRef('e1'), stackOrder: 7, lifecycle: 'retired' }),
      ],
    });
    // 06:00 is before the 07:00 anchor: start today.
    const { habit, newIdentity, entryPatch } = draftToHabit(completeDraft(), data, makeCtx({ nowMin: hm(6) }));
    expect(newIdentity).toBeUndefined();
    expect(entryPatch).toBeUndefined();
    expect(habit).toEqual({
      id: 'id-1',
      identityId: 'ident',
      behavior: 'Đọc sách 20 phút',
      levels: [{ from: TODAY, text: 'Mở sách, đọc 1 trang', reason: 'start' }],
      schedules: [{ from: TODAY, value: { kind: 'daily' } }],
      startDate: TODAY,
      anchor: entryRef('e1'),
      stackOrder: 4,
      location: 'bàn ăn',
      laws: {},
      tasks: [],
      lifecycle: 'active',
      pauses: [],
      createdAt: NOW_ISO,
      updatedAt: NOW_ISO,
    });
  });

  it('starts tomorrow when the anchor already passed today, and honours a given id', () => {
    const { habit } = draftToHabit(completeDraft(), makeData(), makeCtx({ nowMin: hm(9) }), { habitId: 'mine' });
    expect(habit.id).toBe('mine');
    expect(habit.startDate).toBe(back(-1));
    expect(habit.schedules[0]?.from).toBe(back(-1));
    expect(habit.levels[0]?.from).toBe(back(-1));
    expect(draftStartDate(completeDraft(), makeData(), TODAY, hm(9))).toBe(back(-1));
    expect(draftStartDate(completeDraft(), makeData(), TODAY, hm(6, 59))).toBe(TODAY);
  });

  it('creates the identity when it is new, and reuses one with the same statement', () => {
    const ctx = makeCtx();
    const fresh = draftToHabit(
      completeDraft({ identity: { statement: '  chạy bộ ', desiredOutcome: 'chạy 10 km' } }),
      makeData(),
      ctx,
    );
    expect(fresh.newIdentity).toEqual({
      id: 'id-1',
      statement: 'chạy bộ',
      desiredOutcome: 'chạy 10 km',
      order: 2,
      createdAt: NOW_ISO,
      updatedAt: NOW_ISO,
    });
    expect(fresh.habit.identityId).toBe('id-1');
    const same = draftToHabit(completeDraft({ identity: { statement: 'Đọc Sách' } }), makeData(), makeCtx());
    expect(same.newIdentity).toBeUndefined();
    expect(same.habit.identityId).toBe('ident');
  });

  it('creates tasks from obvious and from easy without an attached entry', () => {
    const { habit } = draftToHabit(
      completeDraft({
        laws: {
          obvious: { cue: ' Đặt sách lên bàn ăn ' },
          easy: { prep: 'Kẹp sẵn bút chì' },
          motive: 'đầu óc thư thả',
          attractive: { kind: 'bundle', wanted: '' },
          satisfying: { reward: 'Gạch chân câu thích nhất' },
        },
      }),
      makeData(),
      makeCtx(),
    );
    expect(habit.tasks).toEqual([
      { id: 'id-2', text: 'Đặt sách lên bàn ăn', lever: 'obvious', createdAt: NOW_ISO },
      { id: 'id-3', text: 'Kẹp sẵn bút chì', lever: 'easy', createdAt: NOW_ISO },
    ]);
    expect(habit.laws).toEqual({
      motive: 'đầu óc thư thả',
      obvious: { cue: 'Đặt sách lên bàn ăn', taskId: 'id-2' },
      easy: { prep: 'Kẹp sẵn bút chì', taskId: 'id-3' },
      satisfying: { reward: 'Gạch chân câu thích nhất' },
    });
    const attached = draftToHabit(
      completeDraft({ laws: { easy: { prep: 'Kẹp sẵn bút chì', attachToEntryId: 'wake' } } }),
      makeData(),
      makeCtx(),
    );
    expect(attached.habit.tasks).toEqual([]);
    expect(attached.habit.laws.easy).toEqual({ prep: 'Kẹp sẵn bút chì', attachToEntryId: 'wake' });
  });

  it('writes oftenRushed to the anchor entry only when the draft marked it rushed', () => {
    const { entryPatch } = draftToHabit(completeDraft({ anchorRushed: true }), makeData(), makeCtx());
    expect(entryPatch).toEqual({ id: 'e1', patch: { oftenRushed: true } });
  });

  it('rejects incomplete drafts and anchors that cannot carry habits', () => {
    expect(codeOf(() => draftToHabit(completeDraft({ behavior: '' }), makeData(), makeCtx()))).toBe('DRAFT_INCOMPLETE');
    expect(codeOf(() => draftToHabit(completeDraft({ anchor: entryRef('sleep') }), makeData(), makeCtx()))).toBe(
      'ANCHOR_NOT_ELIGIBLE',
    );
    const young: AppData = makeData({ habits: [makeHabit({ id: 'y', startDate: back(2) })] });
    expect(codeOf(() => draftToHabit(completeDraft({ anchor: habitRef('y') }), young, makeCtx()))).toBe(
      'ANCHOR_NOT_ELIGIBLE',
    );
    expect(codeOf(() => draftToHabit(completeDraft({ identity: { existingId: 'gone' } }), makeData(), makeCtx()))).toBe(
      'NOT_FOUND',
    );
    expect(codeOf(() => draftToHabit(completeDraft({ timeMin: 1440 }), makeData(), makeCtx()))).toBe('INVALID_INPUT');
  });

  it('stacks after a consistent habit anchor and inherits its place in the chain', () => {
    const data = makeData({
      habits: [makeHabit({ id: 'base', startDate: back(30) })],
      checkIns: doneRange('base', back(30), back(1)),
    });
    const { habit } = draftToHabit(completeDraft({ anchor: habitRef('base') }), data, makeCtx({ nowMin: hm(6) }));
    expect(habit).toMatchObject({ anchor: habitRef('base'), stackOrder: 1, startDate: TODAY });
  });
});

describe('a prep entry deleted after it was chosen', () => {
  const data = () =>
    makeData({
      entries: [
        wake(),
        makeEntry({ id: 'e0', label: 'Tắt báo thức', order: 1500, timeMin: hm(6, 35), archivedAt: NOW_ISO }),
        makeEntry({ id: 'e1', label: 'Pha cà phê', order: 2000, timeMin: hm(7), location: 'bàn ăn' }),
        sleep(),
      ],
    });

  it('dropStalePrep drops only an id that no longer names an active entry', () => {
    const live = { easy: { prep: 'Kẹp bút', attachToEntryId: 'e1' } };
    expect(dropStalePrep(data(), live)).toBe(live);
    const none = { motive: 'thư thả' };
    expect(dropStalePrep(data(), none)).toBe(none);
    expect(dropStalePrep(data(), { motive: 'a', easy: { prep: 'Kẹp bút', attachToEntryId: 'e0', taskId: 't' } })).toEqual({
      motive: 'a',
      easy: { prep: 'Kẹp bút', taskId: 't' },
    });
    expect(dropStalePrep(data(), { easy: { prep: 'Kẹp bút', attachToEntryId: 'gone' } })).toEqual({ easy: { prep: 'Kẹp bút' } });
  });

  it('validateStep, canCommit and draftToHabit agree: the prep becomes a one-time task', () => {
    const draft = completeDraft({ laws: { easy: { prep: 'Kẹp sẵn bút chì', attachToEntryId: 'e0' } } });
    expect(validateStep('review', draft, data(), TODAY).ok).toBe(true);
    expect(canCommit(draft)).toBe(true);
    const { habit } = draftToHabit(draft, data(), makeCtx());
    expect(habit.laws.easy).toEqual({ prep: 'Kẹp sẵn bút chì', taskId: 'id-2' });
    expect(habit.tasks).toEqual([{ id: 'id-2', text: 'Kẹp sẵn bút chì', lever: 'easy', createdAt: NOW_ISO }]);
    const unknown = completeDraft({ laws: { easy: { prep: 'x', attachToEntryId: 'gone' } } });
    expect(draftToHabit(unknown, data(), makeCtx()).habit.laws.easy).toEqual({ prep: 'x', taskId: 'id-2' });
  });
});

describe('syncLeverTasks', () => {
  const ctx = makeCtx();
  const prevLaws = { obvious: { cue: 'Đặt sách lên bàn', taskId: 't1' }, easy: { prep: 'Kẹp bút', taskId: 't2' } };
  const prevTasks = [
    { id: 't1', text: 'Đặt sách lên bàn', lever: 'obvious' as const, createdAt: NOW_ISO },
    { id: 't2', text: 'Kẹp bút', lever: 'easy' as const, createdAt: NOW_ISO, doneAt: NOW_ISO },
  ];
  const prev = { laws: prevLaws, tasks: prevTasks };

  it('keeps linked tasks when the levers are unchanged (even when the patch omits taskId)', () => {
    const r = syncLeverTasks({ obvious: { cue: 'Đặt sách lên bàn' }, easy: { prep: 'Kẹp bút' } }, prev, ctx);
    expect(r.tasks).toEqual(prevTasks);
    expect(r.laws).toEqual(prevLaws);
  });

  it('edits an unfinished task in place and replaces a finished one when its text changes', () => {
    const r = syncLeverTasks({ obvious: { cue: 'Đặt sách lên gối' }, easy: { prep: 'Kẹp bút chì' } }, prev, makeCtx());
    expect(r.tasks).toEqual([
      { ...prevTasks[0], text: 'Đặt sách lên gối' },
      prevTasks[1],
      { id: 'id-1', text: 'Kẹp bút chì', lever: 'easy', createdAt: NOW_ISO },
    ]);
    expect(r.laws).toEqual({ obvious: { cue: 'Đặt sách lên gối', taskId: 't1' }, easy: { prep: 'Kẹp bút chì', taskId: 'id-1' } });
  });

  it('drops an unfinished task whose lever went away and keeps finished ones as history', () => {
    const r = syncLeverTasks({ easy: { prep: 'Kẹp bút', attachToEntryId: 'e1' } }, prev, ctx);
    expect(r.tasks).toEqual([prevTasks[1]]);
    expect(r.laws).toEqual({ easy: { prep: 'Kẹp bút', attachToEntryId: 'e1' } });
  });

  it('does not mutate its inputs', () => {
    const next = { obvious: { cue: 'Mới' } };
    const snapshot = JSON.stringify({ next, prev });
    syncLeverTasks(next, prev, makeCtx());
    expect(JSON.stringify({ next, prev })).toBe(snapshot);
  });
});

describe('oneAtATimeNudge', () => {
  it('shows while the newest active habit is younger than 14 days', () => {
    const data = (start: string, lifecycle: 'active' | 'paused' = 'active') =>
      makeData({ habits: [makeHabit({ id: 'old', startDate: back(90) }), makeHabit({ id: 'new', startDate: start, lifecycle })] });
    expect(oneAtATimeNudge(data(back(9)), TODAY)).toEqual({ show: true, daysAgo: 9 });
    expect(oneAtATimeNudge(data(back(3)), TODAY)).toEqual({ show: true, daysAgo: 3 });
    expect(oneAtATimeNudge(data(back(-1)), TODAY)).toEqual({ show: true, daysAgo: 0 });
    expect(oneAtATimeNudge(data(back(13)), TODAY)).toEqual({ show: true, daysAgo: 13 });
    expect(oneAtATimeNudge(data(back(14)), TODAY)).toEqual({ show: false, daysAgo: 0 });
    expect(oneAtATimeNudge(data(back(3), 'paused'), TODAY)).toEqual({ show: false, daysAgo: 0 });
    expect(oneAtATimeNudge(makeData(), TODAY)).toEqual({ show: false, daysAgo: 0 });
  });
});

describe('draftStatement', () => {
  it('reads the existing or typed statement', () => {
    const data = makeData();
    expect(draftStatement(makeDraft({ identity: { existingId: 'ident' } }), data)).toBe('đọc sách');
    expect(draftStatement(makeDraft({ identity: { statement: ' chạy bộ ' } }), data)).toBe('chạy bộ');
    expect(draftStatement(makeDraft(), data)).toBeUndefined();
  });
});
