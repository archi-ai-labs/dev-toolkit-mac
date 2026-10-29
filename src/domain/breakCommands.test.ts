import { describe, expect, it } from 'vitest';
import { childrenOf } from './anchors';
import {
  ackSlipCheck,
  addPlanTask,
  clearSlip,
  completePlanTask,
  createBreakPlan,
  endBreakPlan,
  logAvoided,
  logSlip,
  recordPlanReview,
  removePlanTask,
  snoozePlanReview,
  uncompletePlanTask,
  unlogAvoided,
  updateBreakPlan,
} from './breakCommands';
import { afterReview, avoidedBetween, livePlanFor, slipCheckDue } from './breakPlan';
import { archiveEntry, createHabitFromDraft, moveChildren } from './commands';
import { isDomainError } from './errors';
import {
  NOW_ISO,
  TODAY,
  avoidedEvent,
  back,
  completeDraft,
  entryIn,
  entryRef,
  habitIn,
  habitRef,
  hm,
  makeBreakDraft,
  makeCtx,
  makeData,
  makeEntry,
  makeHabit,
  makeIdentity,
  makePlan,
  planIn,
  sleep,
  slipEvent,
  wake,
} from './testFactories';
import { MAX_TEXT } from './textLimit';
import { logicalToday } from './time';
import type { AppData, BreakPlan, Command, PlanEvent } from './types';
import { validateAppData } from './validation';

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

/** The error code and detail a command throws, or 'ok'. */
function failure(f: () => unknown): { code: string; detail?: unknown } | 'ok' {
  try {
    f();
    return 'ok';
  } catch (e) {
    if (isDomainError(e)) return { code: e.code, detail: e.detail };
    throw e;
  }
}
const codeOf = (f: () => unknown): string => {
  const r = failure(f);
  return r === 'ok' ? r : r.code;
};

const DAY_AFTER = back(-7); // TODAY + 7
const CHARGER = 'Chuyển cục sạc ra khỏi phòng ngủ';
const WIFI = 'Hẹn giờ tắt wifi lúc 23:00';

/** wake 06:30, e1 07:00 (+), minus 07:10 (−, the plan entry), later 07:30 (=), gone (archived, −),
 *  other 21:00 (−, its own live plan), sleep (− bookend). Identities: ident (active), old (archived). */
function scene(plans: BreakPlan[] = []): AppData {
  return makeData({
    entries: [
      wake(),
      makeEntry({ id: 'e1', order: 2000, label: 'Pha cà phê', timeMin: hm(7), rating: '+' }),
      makeEntry({ id: 'minus', order: 3000, label: 'Lướt điện thoại trên giường', timeMin: hm(7, 10), rating: '-' }),
      makeEntry({ id: 'later', order: 4000, label: 'Ăn sáng', timeMin: hm(7, 30), rating: '=' }),
      makeEntry({ id: 'gone', order: 2500, label: 'Đọc báo', rating: '-', archivedAt: NOW_ISO }),
      makeEntry({ id: 'other', order: 5000, label: 'Xem YouTube trên sofa', timeMin: hm(21), rating: '-' }),
      sleep({ rating: '-' }),
    ],
    identities: [
      makeIdentity({ id: 'ident', statement: 'giữ sức khỏe' }),
      makeIdentity({ id: 'old', statement: 'chạy bộ', order: 2, archivedAt: NOW_ISO }),
    ],
    plans: [makePlan({ id: 'pOther', entryId: 'other' }), ...plans],
  });
}

/** scene() with live plan p on 'minus': one hide task (p-t1), one block task (p-t2). */
function withPlan(over: Partial<BreakPlan> = {}): AppData {
  return scene([
    makePlan({
      id: 'p',
      entryId: 'minus',
      difficult: [{ id: 'p-t2', text: WIFI, createdAt: NOW_ISO }],
      ...over,
    }),
  ]);
}

const ended = () => withPlan({ status: 'ended', endedAt: NOW_ISO, reviewOn: undefined });

describe('createBreakPlan', () => {
  it('starts an active plan today with its first review a week ahead', () => {
    const out = run(createBreakPlan, scene(), {
      draft: makeBreakDraft({ precedingEntryId: 'e1', hide: [CHARGER], block: [WIFI] }),
    });
    expect(out.breakPlans['id-1']).toEqual({
      id: 'id-1',
      entryId: 'minus',
      cue: { precedingEntryId: 'e1', feelings: [] },
      invisible: [{ id: 'id-2', text: CHARGER, createdAt: NOW_ISO }],
      difficult: [{ id: 'id-3', text: WIFI, createdAt: NOW_ISO }],
      events: [],
      reviews: [],
      startDate: TODAY,
      status: 'active',
      reviewOn: DAY_AFTER,
      createdAt: NOW_ISO,
      updatedAt: NOW_ISO,
    } satisfies BreakPlan);
    expect(livePlanFor(out, 'minus')?.id).toBe('id-1');
  });

  it('uses the given id, and the result reloads unchanged', () => {
    const out = run(createBreakPlan, scene(), { draft: makeBreakDraft(), id: 'mine' });
    expect(planIn(out, 'mine').invisible[0]?.id).toBe('id-1');
    expect(validateAppData(JSON.parse(JSON.stringify(out)))).toEqual(out);
  });

  it('trims every text, dedupes tasks across both lists and drops empty ones', () => {
    const out = run(createBreakPlan, scene(), {
      draft: makeBreakDraft({
        hide: [`  ${CHARGER} `, '   ', 'chuyển  cục sạc ra khỏi phòng ngủ'],
        block: [CHARGER.toUpperCase(), WIFI, ` ${WIFI}`],
      }),
      id: 'p',
    });
    const p = planIn(out, 'p');
    expect(p.invisible.map((t) => t.text)).toEqual([CHARGER]);
    expect(p.difficult.map((t) => t.text)).toEqual([WIFI]);
  });

  it('builds the statement from its kind and text, and omits it for empty text', () => {
    const iAm = run(createBreakPlan, scene(), {
      draft: makeBreakDraft({ statementKind: 'iAm', statementText: '  để điện thoại ngoài phòng ngủ ' }),
      id: 'p',
    });
    expect(planIn(iAm, 'p').statement).toEqual({ kind: 'iAm', text: 'để điện thoại ngoài phòng ngủ' });
    for (const statementText of [undefined, '', '   ']) {
      const none = run(createBreakPlan, scene(), { draft: makeBreakDraft({ statementText }), id: 'p' });
      expect(planIn(none, 'p')).not.toHaveProperty('statement');
    }
  });

  it('keeps the cue, need and optional texts trimmed, and drops what is empty', () => {
    const out = run(createBreakPlan, scene(), {
      draft: makeBreakDraft({
        identityId: 'ident',
        feelings: ['tired', 'bored', 'tired'],
        people: '  một mình ',
        need: 'other',
        needNote: ' cho có việc trong tay ',
        unattractive: { reframe: '   ', pointAndCall: ' Mình sắp lướt. ' },
        unsatisfying: { partner: '', consequence: '  ' },
      }),
      id: 'p',
    });
    const p = planIn(out, 'p');
    expect(p).toMatchObject({
      identityId: 'ident',
      cue: { feelings: ['tired', 'bored'], people: 'một mình' },
      need: 'other',
      needNote: 'cho có việc trong tay',
      unattractive: { pointAndCall: 'Mình sắp lướt.' },
    });
    expect(p.cue).not.toHaveProperty('precedingEntryId');
    expect(p.unattractive).not.toHaveProperty('reframe');
    expect(p).not.toHaveProperty('unsatisfying');
  });

  it('keeps needNote only with need other', () => {
    const out = run(createBreakPlan, scene(), { draft: makeBreakDraft({ need: 'rest', needNote: 'ngủ bù' }), id: 'p' });
    expect(planIn(out, 'p').need).toBe('rest');
    expect(planIn(out, 'p')).not.toHaveProperty('needNote');
    const blank = run(createBreakPlan, scene(), { draft: makeBreakDraft({ need: 'other', needNote: '  ' }), id: 'p' });
    expect(planIn(blank, 'p')).not.toHaveProperty('needNote');
  });

  it('accepts the wake bookend as the cue (an earlier active entry)', () => {
    const out = run(createBreakPlan, scene(), { draft: makeBreakDraft({ precedingEntryId: 'wake' }), id: 'p' });
    expect(planIn(out, 'p').cue.precedingEntryId).toBe('wake');
  });

  it('refuses an entry that is unknown or archived with NOT_FOUND', () => {
    for (const entryId of ['nope', 'gone']) {
      expect(failure(() => run(createBreakPlan, scene(), { draft: makeBreakDraft({ entryId }) }))).toEqual({
        code: 'NOT_FOUND',
        detail: { entryId },
      });
    }
  });

  it('refuses a bookend, an entry not rated −, and an entry with a live plan with PLAN_NOT_ELIGIBLE', () => {
    expect(failure(() => run(createBreakPlan, scene(), { draft: makeBreakDraft({ entryId: 'sleep' }) }))).toEqual({
      code: 'PLAN_NOT_ELIGIBLE',
      detail: { reason: 'bookend' },
    });
    expect(failure(() => run(createBreakPlan, scene(), { draft: makeBreakDraft({ entryId: 'e1' }) }))).toEqual({
      code: 'PLAN_NOT_ELIGIBLE',
      detail: { reason: 'notMinus' },
    });
    expect(failure(() => run(createBreakPlan, scene(), { draft: makeBreakDraft({ entryId: 'other' }) }))).toEqual({
      code: 'PLAN_NOT_ELIGIBLE',
      detail: { reason: 'hasPlan', planId: 'pOther' },
    });
  });

  it('allows a new plan once the old one has ended', () => {
    const out = run(createBreakPlan, ended(), { draft: makeBreakDraft(), id: 'p2' });
    expect(livePlanFor(out, 'minus')?.id).toBe('p2');
    expect(planIn(out, 'p').status).toBe('ended');
  });

  it('refuses a draft without a one-time task with PLAN_INCOMPLETE', () => {
    for (const lists of [{ hide: [], block: [] }, { hide: ['  '], block: ['', ' \n '] }]) {
      expect(codeOf(() => run(createBreakPlan, scene(), { draft: makeBreakDraft(lists) }))).toBe('PLAN_INCOMPLETE');
    }
  });

  it.each([
    ['an archived identity', { identityId: 'old' }],
    ['an unknown identity', { identityId: 'nobody' }],
    ['a cue that comes later', { precedingEntryId: 'later' }],
    ['a cue that is the entry itself', { precedingEntryId: 'minus' }],
    ['an archived cue', { precedingEntryId: 'gone' }],
    ['an unknown cue', { precedingEntryId: 'nope' }],
    ['an unknown feeling', { feelings: ['Mệt'] as never }],
    ['an unknown need', { need: 'sleep' as never }],
    ['an unknown statement kind', { statementKind: 'iWas' as never, statementText: 'x' }],
  ])('refuses %s with INVALID_INPUT', (_name, over) => {
    expect(codeOf(() => run(createBreakPlan, scene(), { draft: makeBreakDraft(over) }))).toBe('INVALID_INPUT');
  });

  it('refuses an id that already exists with INVALID_INPUT', () => {
    expect(codeOf(() => run(createBreakPlan, ended(), { draft: makeBreakDraft(), id: 'p' }))).toBe('INVALID_INPUT');
    let n = 0;
    const clash = makeCtx({ newId: () => (n++ === 0 ? 'pOther' : `t${n}`) });
    expect(codeOf(() => run(createBreakPlan, scene(), { draft: makeBreakDraft() }, clash))).toBe('INVALID_INPUT');
  });
});

describe('updateBreakPlan', () => {
  const full = () =>
    withPlan({
      identityId: 'ident',
      statement: { kind: 'iAmNot', text: 'lướt điện thoại trên giường' },
      cue: { precedingEntryId: 'e1', feelings: ['tired'], people: 'một mình' },
      need: 'other',
      needNote: 'cho có việc trong tay',
      unattractive: { reframe: 'Dậy nhẹ đầu', pointAndCall: 'Mình sắp lướt.' },
      unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' },
    });
  const update = (data: AppData, patch: Parameters<typeof updateBreakPlan>[1]['patch'], ctx = makeCtx({ now: '2026-10-22T05:00:00.000Z' })) =>
    planIn(run(updateBreakPlan, data, { id: 'p', patch }, ctx), 'p');

  it('clears a field given with undefined, and stamps updatedAt', () => {
    const p = update(full(), { identityId: undefined, statement: undefined, need: undefined, unattractive: undefined, unsatisfying: undefined });
    for (const key of ['identityId', 'statement', 'need', 'needNote', 'unattractive', 'unsatisfying']) expect(p).not.toHaveProperty(key);
    expect(p.updatedAt).toBe('2026-10-22T05:00:00.000Z');
    expect(p.cue).toEqual({ precedingEntryId: 'e1', feelings: ['tired'], people: 'một mình' });
  });

  it('trims a new statement and clears it for empty text', () => {
    expect(update(full(), { statement: { kind: 'iAm', text: ' người dậy sớm ' } }).statement).toEqual({ kind: 'iAm', text: 'người dậy sớm' });
    expect(update(full(), { statement: { kind: 'iAm', text: '  ' } })).not.toHaveProperty('statement');
  });

  it('merges the cue by key: an absent key keeps its value, undefined or empty text clears it', () => {
    expect(update(full(), { cue: { feelings: ['bored', 'stressed'] } }).cue).toEqual({
      precedingEntryId: 'e1',
      feelings: ['bored', 'stressed'],
      people: 'một mình',
    });
    expect(update(full(), { cue: { precedingEntryId: undefined, feelings: [], people: ' ' } }).cue).toEqual({ feelings: [] });
    expect(update(full(), { cue: { precedingEntryId: 'wake', feelings: ['tired'] } }).cue.precedingEntryId).toBe('wake');
  });

  it('merges the optional text groups by key and drops a group with no text left', () => {
    expect(update(full(), { unattractive: { reframe: ' Có thời gian uống nước ' } }).unattractive).toEqual({
      reframe: 'Có thời gian uống nước',
      pointAndCall: 'Mình sắp lướt.',
    });
    expect(update(full(), { unattractive: { pointAndCall: '' } }).unattractive).toEqual({ reframe: 'Dậy nhẹ đầu' });
    expect(update(full(), { unsatisfying: { partner: '', consequence: undefined } })).not.toHaveProperty('unsatisfying');
    expect(update(withPlan(), { unsatisfying: { partner: ' Lan ' } }).unsatisfying).toEqual({ partner: 'Lan' });
  });

  it('keeps needNote only while need is other', () => {
    expect(update(full(), { need: 'stress' })).not.toHaveProperty('needNote');
    expect(update(full(), { needNote: ' cầm cho đỡ trống tay ' }).needNote).toBe('cầm cho đỡ trống tay');
    expect(update(full(), { needNote: '' })).not.toHaveProperty('needNote');
    expect(update(withPlan({ need: 'rest' }), { needNote: 'x' })).not.toHaveProperty('needNote');
    expect(update(withPlan(), { need: 'other', needNote: 'x' })).toMatchObject({ need: 'other', needNote: 'x' });
  });

  it('applies the create checks to new references', () => {
    for (const patch of [
      { identityId: 'old' },
      { identityId: 'nobody' },
      { cue: { precedingEntryId: 'later', feelings: [] } },
      { cue: { precedingEntryId: 'gone', feelings: [] } },
      { cue: { feelings: ['Mệt'] as never } },
      { need: 'sleep' as never },
      { statement: { kind: 'iWas' as never, text: 'x' } },
    ]) {
      expect(codeOf(() => run(updateBreakPlan, full(), { id: 'p', patch }))).toBe('INVALID_INPUT');
    }
  });

  it('keeps an unchanged identity or cue entry that was archived since, so other edits still save', () => {
    const data = withPlan({ identityId: 'old', cue: { precedingEntryId: 'gone', feelings: [] } });
    const p = update(data, { identityId: 'old', cue: { precedingEntryId: 'gone', feelings: ['bored'] } });
    expect(p).toMatchObject({ identityId: 'old', cue: { precedingEntryId: 'gone', feelings: ['bored'] } });
  });

  it('returns the same document when nothing changes', () => {
    const data = full();
    const patch = {
      identityId: 'ident',
      statement: { kind: 'iAmNot' as const, text: ' lướt điện thoại trên giường ' },
      cue: { feelings: ['tired' as const] },
      needNote: 'cho có việc trong tay',
      unattractive: { reframe: 'Dậy nhẹ đầu' },
    };
    expect(updateBreakPlan(data, { id: 'p', patch }, makeCtx())).toBe(data);
    expect(updateBreakPlan(data, { id: 'p', patch: {} }, makeCtx())).toBe(data);
  });

  it('refuses an unknown plan and an ended one', () => {
    expect(codeOf(() => run(updateBreakPlan, full(), { id: 'nope', patch: {} }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(updateBreakPlan, ended(), { id: 'p', patch: { need: 'rest' } }))).toBe('PLAN_NOT_ACTIVE');
  });
});

describe('plan tasks', () => {
  it('addPlanTask appends to the lever list, trimmed', () => {
    const hide = planIn(run(addPlanTask, withPlan(), { planId: 'p', lever: 'hide', text: ' Gỡ app khỏi màn hình chính ', id: 't9' }), 'p');
    expect(hide.invisible.map((t) => t.id)).toEqual(['p-t1', 't9']);
    expect(hide.invisible[1]).toEqual({ id: 't9', text: 'Gỡ app khỏi màn hình chính', createdAt: NOW_ISO });
    const block = planIn(run(addPlanTask, withPlan(), { planId: 'p', lever: 'block', text: 'Bật giới hạn thời gian cho app' }), 'p');
    expect(block.difficult.map((t) => [t.id, t.text])).toEqual([
      ['p-t2', WIFI],
      ['id-1', 'Bật giới hạn thời gian cho app'],
    ]);
  });

  it('addPlanTask refuses empty and duplicate text (across both lists), a used id and an unknown lever', () => {
    const add = (text: string, lever: 'hide' | 'block' = 'hide', id?: string) =>
      failure(() => run(addPlanTask, withPlan(), { planId: 'p', lever, text, id }));
    expect(add('   ')).toEqual({ code: 'INVALID_INPUT', detail: { reason: 'empty' } });
    expect(add(` ${WIFI.toLowerCase()} `)).toEqual({ code: 'INVALID_INPUT', detail: { reason: 'duplicate' } });
    expect(add(CHARGER, 'block')).toEqual({ code: 'INVALID_INPUT', detail: { reason: 'duplicate' } });
    expect(codeOf(() => run(addPlanTask, withPlan(), { planId: 'p', lever: 'hide', text: 'x', id: 'p-t2' }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(addPlanTask, withPlan(), { planId: 'p', lever: 'obvious' as never, text: 'x' }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(addPlanTask, withPlan(), { planId: 'nope', lever: 'hide', text: 'x' }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(addPlanTask, ended(), { planId: 'p', lever: 'hide', text: 'x' }))).toBe('PLAN_NOT_ACTIVE');
  });

  it('completePlanTask stamps doneAt; again is a no-op', () => {
    const done = run(completePlanTask, withPlan(), { planId: 'p', taskId: 'p-t2' });
    expect(planIn(done, 'p').difficult[0]?.doneAt).toBe(NOW_ISO);
    expect(planIn(done, 'p').updatedAt).toBe(NOW_ISO);
    expect(completePlanTask(done, { planId: 'p', taskId: 'p-t2' }, makeCtx({ now: '2026-10-23T00:00:00.000Z' }))).toBe(done);
  });

  it('uncompletePlanTask removes doneAt; on an open task it is a no-op', () => {
    const data = withPlan({ invisible: [{ id: 'p-t1', text: CHARGER, doneAt: NOW_ISO, createdAt: NOW_ISO }] });
    const open = run(uncompletePlanTask, data, { planId: 'p', taskId: 'p-t1' });
    expect(planIn(open, 'p').invisible[0]).toEqual({ id: 'p-t1', text: CHARGER, createdAt: NOW_ISO });
    expect(uncompletePlanTask(open, { planId: 'p', taskId: 'p-t1' }, makeCtx())).toBe(open);
  });

  it('removePlanTask removes from either list but never the last task', () => {
    const one = run(removePlanTask, withPlan(), { planId: 'p', taskId: 'p-t1' });
    expect(planIn(one, 'p').invisible).toEqual([]);
    expect(planIn(one, 'p').difficult.map((t) => t.id)).toEqual(['p-t2']);
    expect(failure(() => run(removePlanTask, one, { planId: 'p', taskId: 'p-t2' }))).toEqual({
      code: 'INVALID_INPUT',
      detail: { reason: 'lastTask' },
    });
  });

  it('task commands refuse an unknown task, an unknown plan and an ended plan', () => {
    for (const cmd of [completePlanTask, uncompletePlanTask, removePlanTask]) {
      expect(failure(() => run(cmd, withPlan(), { planId: 'p', taskId: 'nope' }))).toEqual({
        code: 'NOT_FOUND',
        detail: { planId: 'p', taskId: 'nope' },
      });
      expect(codeOf(() => run(cmd, withPlan(), { planId: 'nope', taskId: 'p-t1' }))).toBe('NOT_FOUND');
      expect(codeOf(() => run(cmd, ended(), { planId: 'p', taskId: 'p-t1' }))).toBe('PLAN_NOT_ACTIVE');
    }
  });
});

const events = (data: AppData) => planIn(data, 'p').events;
const avoidedToday = (data: AppData, today = TODAY) => events(data).filter((e) => e.type === 'avoided' && e.date === today).length;

/** Applies `cmd` n times, each one minute later. */
function repeat(cmd: Command<{ planId: string }>, data: AppData, n: number): AppData {
  let d = data;
  for (let i = 0; i < n; i++) d = cmd(d, { planId: 'p' }, makeCtx({ now: `2026-10-22T04:${String(i).padStart(2, '0')}:00.000Z` }));
  return d;
}

describe('logAvoided and unlogAvoided', () => {
  it('appends an avoided event for logical today at now', () => {
    const out = run(logAvoided, withPlan(), { planId: 'p' });
    expect(events(out)).toEqual([{ date: TODAY, at: NOW_ISO, type: 'avoided' }]);
    expect(planIn(out, 'p').updatedAt).toBe(NOW_ISO);
  });

  it('allows the 20th of a day and refuses the 21st with dailyCap; yesterday does not count', () => {
    const yesterday = Array.from({ length: 20 }, (_, i) => avoidedEvent(back(1), i));
    const twenty = repeat(logAvoided, withPlan({ events: yesterday }), 20);
    expect(avoidedToday(twenty)).toBe(20);
    expect(failure(() => run(logAvoided, twenty, { planId: 'p' }))).toEqual({ code: 'INVALID_INPUT', detail: { reason: 'dailyCap' } });
    const tomorrow = makeCtx({ today: back(-1), now: '2026-10-23T03:00:00.000Z' });
    expect(avoidedToday(run(logAvoided, twenty, { planId: 'p' }, tomorrow), back(-1))).toBe(1);
  });

  it("at 00:40 with the day starting at 04:00, the event goes to yesterday's DateKey", () => {
    const at = new Date(2026, 9, 22, 0, 40); // local 00:40 in whichever TZ the run uses
    const today = logicalToday(at, 240);
    expect(today).toBe('2026-10-21');
    const out = run(logAvoided, withPlan(), { planId: 'p' }, makeCtx({ today, now: at.toISOString(), nowMin: 40 }));
    expect(events(out)).toEqual([{ date: '2026-10-21', at: at.toISOString(), type: 'avoided' }]);
  });

  it('keeps events ascending by (date, at), even when the clock went back', () => {
    const later = { date: TODAY, at: '2026-10-22T09:00:00.000Z', type: 'avoided' } satisfies PlanEvent;
    const out = run(logAvoided, withPlan({ events: [avoidedEvent(back(1)), later] }), { planId: 'p' });
    expect(events(out).map((e) => e.at)).toEqual([avoidedEvent(back(1)).at, NOW_ISO, later.at]);
  });

  it('refuses an ended plan and an unknown one', () => {
    expect(codeOf(() => run(logAvoided, ended(), { planId: 'p' }))).toBe('PLAN_NOT_ACTIVE');
    expect(codeOf(() => run(logAvoided, withPlan(), { planId: 'nope' }))).toBe('NOT_FOUND');
  });

  it("unlogAvoided removes only today's latest avoided event", () => {
    const data = withPlan({ events: [avoidedEvent(back(1)), avoidedEvent(TODAY, 0), slipEvent(TODAY), avoidedEvent(TODAY, 30)] });
    const out = run(unlogAvoided, data, { planId: 'p' });
    expect(events(out)).toEqual([avoidedEvent(back(1)), avoidedEvent(TODAY, 0), slipEvent(TODAY)]);
  });

  it('unlogAvoided is a no-op with nothing avoided today, and refuses an ended plan', () => {
    const data = withPlan({ events: [avoidedEvent(back(1)), slipEvent(TODAY)] });
    expect(unlogAvoided(data, { planId: 'p' }, makeCtx())).toBe(data);
    expect(codeOf(() => run(unlogAvoided, ended(), { planId: 'p' }))).toBe('PLAN_NOT_ACTIVE');
  });
});

describe('logSlip and clearSlip', () => {
  const slips = (data: AppData) => events(data).filter((e) => e.type === 'slip');

  it('appends one slip for today, with the trimmed note when it has text', () => {
    const out = run(logSlip, withPlan({ events: [avoidedEvent(TODAY)] }), { planId: 'p', cueNote: ' vừa tắt báo thức ' });
    expect(events(out)).toEqual([avoidedEvent(TODAY), { date: TODAY, at: NOW_ISO, type: 'slip', cueNote: 'vừa tắt báo thức' }]);
    expect(slips(run(logSlip, withPlan(), { planId: 'p' }))).toEqual([{ date: TODAY, at: NOW_ISO, type: 'slip' }]);
    expect(slips(run(logSlip, withPlan(), { planId: 'p', cueNote: '  ' }))).toEqual([{ date: TODAY, at: NOW_ISO, type: 'slip' }]);
  });

  it('keeps one slip per day: a repeat only updates the note', () => {
    const first = run(logSlip, withPlan(), { planId: 'p' });
    const later = makeCtx({ now: '2026-10-22T09:00:00.000Z' });
    const noted = run(logSlip, first, { planId: 'p', cueNote: 'mệt' }, later);
    expect(slips(noted)).toEqual([{ date: TODAY, at: NOW_ISO, type: 'slip', cueNote: 'mệt' }]);
    expect(planIn(noted, 'p').updatedAt).toBe(later.now);
    expect(slips(run(logSlip, noted, { planId: 'p', cueNote: 'chán' }))).toEqual([{ date: TODAY, at: NOW_ISO, type: 'slip', cueNote: 'chán' }]);
  });

  it('a repeat with no note keeps it, the same note is a no-op, and an empty note clears it', () => {
    const noted = withPlan({ events: [slipEvent(TODAY, 'mệt')] });
    expect(logSlip(noted, { planId: 'p' }, makeCtx())).toBe(noted);
    expect(logSlip(noted, { planId: 'p', cueNote: ' mệt ' }, makeCtx())).toBe(noted);
    expect(slips(run(logSlip, noted, { planId: 'p', cueNote: '' }))).toEqual([{ date: TODAY, at: slipEvent(TODAY).at, type: 'slip' }]);
  });

  it('never removes an avoided event and leaves earlier slips alone', () => {
    const data = withPlan({ events: [slipEvent(back(1), 'chán'), avoidedEvent(TODAY, 0), avoidedEvent(TODAY, 1)] });
    const out = run(logSlip, data, { planId: 'p', cueNote: 'mệt' });
    expect(avoidedToday(out)).toBe(2);
    expect(slips(out).map((e) => [e.date, e.cueNote])).toEqual([
      [back(1), 'chán'],
      [TODAY, 'mệt'],
    ]);
  });

  it('with a date, edits only the note of the slip on that date', () => {
    const data = withPlan({ events: [slipEvent(back(1), 'mệt'), slipEvent(TODAY)] });
    const noted = run(logSlip, data, { planId: 'p', date: back(1), cueNote: ' chán ' });
    expect(slips(noted)).toEqual([slipEvent(back(1), 'chán'), slipEvent(TODAY)]);
    expect(slips(run(logSlip, data, { planId: 'p', date: back(1), cueNote: '' }))).toEqual([slipEvent(back(1)), slipEvent(TODAY)]);
    expect(logSlip(data, { planId: 'p', date: back(1) }, makeCtx())).toBe(data);
    expect(logSlip(data, { planId: 'p', date: back(1), cueNote: 'mệt' }, makeCtx())).toBe(data);
  });

  it('with a date and no slip on it, never appends: a dialog open across the day boundary keeps one slip', () => {
    // Logged at 03:58 on logical day back(1); the note is saved at 04:01, when the logical day is TODAY.
    const data = withPlan({ events: [slipEvent(back(1))] });
    const out = run(logSlip, data, { planId: 'p', date: back(1), cueNote: 'mệt' });
    expect(slips(out)).toEqual([slipEvent(back(1), 'mệt')]);
    expect(slipCheckDue(planIn(out, 'p'), entryIn(out, 'minus'), TODAY)).toBe(false);
    // The slip was removed meanwhile ("Bỏ ghi lỡ" in another tab): nothing to edit.
    expect(logSlip(data, { planId: 'p', date: TODAY, cueNote: 'mệt' }, makeCtx())).toBe(data);
  });

  it('refuses a date that is not a DateKey', () => {
    expect(failure(() => run(logSlip, withPlan(), { planId: 'p', date: '2026-10-22T03:00' }))).toEqual({
      code: 'INVALID_INPUT',
      detail: { date: '2026-10-22T03:00' },
    });
  });

  it("clearSlip removes today's slip only; with none it is a no-op", () => {
    const data = withPlan({ events: [slipEvent(back(1)), avoidedEvent(TODAY), slipEvent(TODAY, 'mệt')] });
    expect(events(run(clearSlip, data, { planId: 'p' }))).toEqual([slipEvent(back(1)), avoidedEvent(TODAY)]);
    const none = withPlan({ events: [slipEvent(back(1))] });
    expect(clearSlip(none, { planId: 'p' }, makeCtx())).toBe(none);
  });

  it('refuses an ended plan and an unknown one', () => {
    for (const cmd of [logSlip, clearSlip] as Command<{ planId: string }>[]) {
      expect(codeOf(() => run(cmd, ended(), { planId: 'p' }))).toBe('PLAN_NOT_ACTIVE');
      expect(codeOf(() => run(cmd, withPlan(), { planId: 'nope' }))).toBe('NOT_FOUND');
    }
  });
});

describe('ackSlipCheck', () => {
  it('sets slipCheckAckOn to the latest slip, hiding the check until the next slip', () => {
    const data = withPlan({ events: [slipEvent(back(2)), slipEvent(back(1))] });
    const entry = entryIn(data, 'minus');
    expect(slipCheckDue(planIn(data, 'p'), entry, TODAY)).toBe(true);
    const acked = run(ackSlipCheck, data, { planId: 'p' });
    expect(planIn(acked, 'p').slipCheckAckOn).toBe(back(1));
    expect(slipCheckDue(planIn(acked, 'p'), entry, TODAY)).toBe(false);
    expect(slipCheckDue(planIn(acked, 'p'), entry, back(-1))).toBe(false);
    expect(ackSlipCheck(acked, { planId: 'p' }, makeCtx())).toBe(acked);
  });

  it('a slip logged after the ack on the same day brings the check back, on that day and the next', () => {
    const data = withPlan({ events: [slipEvent(back(2)), slipEvent(back(1))] });
    const entry = entryIn(data, 'minus');
    const acked = run(ackSlipCheck, data, { planId: 'p' }, makeCtx({ now: `${TODAY}T01:00:00.000Z` }));
    const slipped = run(logSlip, acked, { planId: 'p' }, makeCtx({ now: `${TODAY}T13:00:00.000Z` }));
    expect(slipCheckDue(planIn(slipped, 'p'), entry, TODAY)).toBe(true);
    expect(slipCheckDue(planIn(slipped, 'p'), entry, back(-1))).toBe(true);
    const again = run(ackSlipCheck, slipped, { planId: 'p' });
    expect(planIn(again, 'p').slipCheckAckOn).toBe(TODAY);
    expect(slipCheckDue(planIn(again, 'p'), entry, TODAY)).toBe(false);
  });

  it('is a no-op without a slip', () => {
    const data = withPlan({ events: [avoidedEvent(TODAY)] });
    expect(ackSlipCheck(data, { planId: 'p' }, makeCtx())).toBe(data);
  });

  it('refuses an ended plan and an unknown one', () => {
    expect(codeOf(() => run(ackSlipCheck, ended(), { planId: 'p' }))).toBe('PLAN_NOT_ACTIVE');
    expect(codeOf(() => run(ackSlipCheck, withPlan(), { planId: 'nope' }))).toBe('NOT_FOUND');
  });
});

describe('reviews', () => {
  it('recordPlanReview appends today at now and moves the next review 28 days ahead', () => {
    const data = withPlan({ reviewOn: back(1), reviews: [{ on: back(30), helped: 'unsure' }] });
    const p = planIn(run(recordPlanReview, data, { planId: 'p', helped: 'hide', cue: 'less' }), 'p');
    expect(p.reviews).toEqual([{ on: back(30), helped: 'unsure' }, { on: TODAY, at: NOW_ISO, helped: 'hide', cue: 'less' }]);
    expect(p.reviewOn).toBe(back(-28));
    expect(planIn(run(recordPlanReview, data, { planId: 'p' }), 'p').reviews.at(-1)).toEqual({ on: TODAY, at: NOW_ISO });
  });

  it('recordPlanReview replaces a review already recorded today, which takes the new time', () => {
    const first = run(recordPlanReview, withPlan(), { planId: 'p', helped: 'block' });
    const later = makeCtx({ now: '2026-10-22T09:00:00.000Z' });
    const second = run(recordPlanReview, first, { planId: 'p', cue: 'gone' }, later);
    expect(planIn(second, 'p').reviews).toEqual([{ on: TODAY, at: later.now, cue: 'gone' }]);
    expect(recordPlanReview(second, { planId: 'p', cue: 'gone' }, later)).toBe(second);
  });

  it('what is logged after a review, even later on its day, belongs to the next review', () => {
    let data = withPlan({ events: [avoidedEvent(TODAY, 0)] });
    data = run(recordPlanReview, data, { planId: 'p' }, makeCtx({ now: `${TODAY}T03:00:00.000Z` }));
    data = run(logAvoided, data, { planId: 'p' }, makeCtx({ now: `${TODAY}T05:00:00.000Z` }));
    data = run(logAvoided, data, { planId: 'p' }, makeCtx({ now: `${TODAY}T06:00:00.000Z` }));
    data = run(logSlip, data, { planId: 'p', cueNote: 'mệt' }, makeCtx({ now: `${TODAY}T07:00:00.000Z` }));
    const p = planIn(data, 'p');
    const last = p.reviews.at(-1);
    expect(p.events.filter(afterReview(last)).map((e) => e.at)).toEqual([
      `${TODAY}T05:00:00.000Z`,
      `${TODAY}T06:00:00.000Z`,
      `${TODAY}T07:00:00.000Z`,
    ]);
    expect(avoidedBetween(p, last, back(-28))).toBe(2);
  });

  it('recordPlanReview accepts only a lever the plan uses, or unsure', () => {
    // withPlan uses hide and block; attract and contract need text.
    expect(failure(() => run(recordPlanReview, withPlan(), { planId: 'p', helped: 'contract' }))).toEqual({
      code: 'INVALID_INPUT',
      detail: { helped: 'contract', reason: 'unusedLever' },
    });
    expect(codeOf(() => run(recordPlanReview, withPlan(), { planId: 'p', helped: 'attract' }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(recordPlanReview, withPlan(), { planId: 'p', helped: 'unsure' }))).toBe('ok');
    const withContract = withPlan({ unsatisfying: { partner: 'Lan' } });
    expect(codeOf(() => run(recordPlanReview, withContract, { planId: 'p', helped: 'contract' }))).toBe('ok');
    expect(codeOf(() => run(recordPlanReview, withPlan(), { planId: 'p', helped: 'obvious' as never }))).toBe('INVALID_INPUT');
    expect(codeOf(() => run(recordPlanReview, withPlan(), { planId: 'p', cue: 'more' as never }))).toBe('INVALID_INPUT');
  });

  it('snoozePlanReview moves a due review a week ahead and is a no-op otherwise', () => {
    const due = withPlan({ reviewOn: TODAY });
    expect(planIn(run(snoozePlanReview, due, { planId: 'p' }), 'p').reviewOn).toBe(DAY_AFTER);
    const overdue = withPlan({ reviewOn: back(3) });
    expect(planIn(run(snoozePlanReview, overdue, { planId: 'p' }), 'p').reviewOn).toBe(DAY_AFTER);
    const notDue = withPlan({ reviewOn: back(-1) });
    expect(snoozePlanReview(notDue, { planId: 'p' }, makeCtx())).toBe(notDue);
  });

  it('refuses an ended plan and an unknown one', () => {
    for (const cmd of [recordPlanReview, snoozePlanReview] as Command<{ planId: string }>[]) {
      expect(codeOf(() => run(cmd, ended(), { planId: 'p' }))).toBe('PLAN_NOT_ACTIVE');
      expect(codeOf(() => run(cmd, withPlan(), { planId: 'nope' }))).toBe('NOT_FOUND');
    }
  });
});

describe('endBreakPlan', () => {
  it('ends an active plan: endedAt now, reviewOn removed, history kept', () => {
    const data = withPlan({ events: [avoidedEvent(back(2)), slipEvent(back(1))], reviews: [{ on: back(1) }] });
    const out = run(endBreakPlan, data, { id: 'p' });
    const p = planIn(out, 'p');
    expect(p).toMatchObject({ status: 'ended', endedAt: NOW_ISO, updatedAt: NOW_ISO });
    expect(p).not.toHaveProperty('reviewOn');
    expect(p.events).toEqual(planIn(data, 'p').events);
    expect(p.reviews).toEqual(planIn(data, 'p').reviews);
    expect(livePlanFor(out, 'minus')).toBeUndefined();
    expect(validateAppData(JSON.parse(JSON.stringify(out)))).toEqual(out);
  });

  it('on an ended plan it throws PLAN_NOT_ACTIVE and changes nothing', () => {
    const data = ended();
    const before = JSON.stringify(data);
    expect(failure(() => run(endBreakPlan, data, { id: 'p' }))).toEqual({ code: 'PLAN_NOT_ACTIVE', detail: { planId: 'p' } });
    expect(JSON.stringify(data)).toBe(before);
    expect(codeOf(() => run(endBreakPlan, data, { id: 'nope' }))).toBe('NOT_FOUND');
  });

  it('history never changes: every plan command refuses an ended plan', () => {
    const data = ended();
    const calls: (() => AppData)[] = [
      () => run(updateBreakPlan, data, { id: 'p', patch: {} }),
      () => run(addPlanTask, data, { planId: 'p', lever: 'hide', text: 'x' }),
      () => run(completePlanTask, data, { planId: 'p', taskId: 'p-t1' }),
      () => run(uncompletePlanTask, data, { planId: 'p', taskId: 'p-t1' }),
      () => run(removePlanTask, data, { planId: 'p', taskId: 'p-t1' }),
      () => run(logAvoided, data, { planId: 'p' }),
      () => run(unlogAvoided, data, { planId: 'p' }),
      () => run(logSlip, data, { planId: 'p' }),
      () => run(clearSlip, data, { planId: 'p' }),
      () => run(ackSlipCheck, data, { planId: 'p' }),
      () => run(recordPlanReview, data, { planId: 'p' }),
      () => run(snoozePlanReview, data, { planId: 'p' }),
      () => run(endBreakPlan, data, { id: 'p' }),
    ];
    expect(calls.map(codeOf)).toEqual(calls.map(() => 'PLAN_NOT_ACTIVE'));
  });
});

describe('moveChildren', () => {
  /** minus anchors m2 (stack 1), m1 (stack 2, with m1c chained on it) and a retired one; e1 already
   *  anchors x1 (stack 3). The plan on minus has ended. */
  const anchored = () => {
    const base = ended();
    return {
      ...base,
      habits: Object.fromEntries(
        [
          makeHabit({ id: 'm1', anchor: entryRef('minus'), stackOrder: 2 }),
          makeHabit({ id: 'm2', anchor: entryRef('minus'), stackOrder: 1 }),
          makeHabit({ id: 'mR', anchor: entryRef('minus'), stackOrder: 3, lifecycle: 'retired' }),
          makeHabit({ id: 'm1c', anchor: habitRef('m1'), stackOrder: 1 }),
          makeHabit({ id: 'x1', anchor: entryRef('e1'), stackOrder: 3 }),
        ].map((h) => [h.id, h]),
      ),
    };
  };

  it("appends the entry's direct children after the target's children, in order, with their stacks", () => {
    const out = run(moveChildren, anchored(), { entryId: 'minus', to: entryRef('e1') });
    expect(childrenOf(out, entryRef('e1')).map((h) => [h.id, h.stackOrder])).toEqual([
      ['x1', 3],
      ['m2', 4],
      ['m1', 5],
    ]);
    expect(habitIn(out, 'm1').updatedAt).toBe(NOW_ISO);
    expect(habitIn(out, 'm1c').anchor).toEqual(habitRef('m1'));
    expect(habitIn(out, 'mR').anchor).toEqual(entryRef('minus'));
    expect(childrenOf(out, entryRef('minus'))).toEqual([]);
  });

  it('rejects a target with a live plan, the sleep bookend and a cycle', () => {
    expect(failure(() => run(moveChildren, anchored(), { entryId: 'minus', to: entryRef('other') }))).toEqual({
      code: 'ANCHOR_NOT_ELIGIBLE',
      detail: { anchor: entryRef('other'), reason: 'breakPlan' },
    });
    expect(codeOf(() => run(moveChildren, anchored(), { entryId: 'minus', to: entryRef('sleep') }))).toBe('ANCHOR_NOT_ELIGIBLE');
    expect(codeOf(() => run(moveChildren, anchored(), { entryId: 'minus', to: habitRef('m1c') }))).toBe('ANCHOR_CYCLE');
  });

  it('refuses an unknown or archived entry and an unknown target', () => {
    expect(codeOf(() => run(moveChildren, anchored(), { entryId: 'nope', to: entryRef('e1') }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(moveChildren, anchored(), { entryId: 'gone', to: entryRef('e1') }))).toBe('NOT_FOUND');
    expect(codeOf(() => run(moveChildren, anchored(), { entryId: 'minus', to: entryRef('nope') }))).toBe('NOT_FOUND');
  });

  it('is a no-op without children, or onto the entry itself', () => {
    const data = anchored();
    expect(moveChildren(data, { entryId: 'later', to: entryRef('other') }, makeCtx())).toBe(data);
    expect(moveChildren(data, { entryId: 'minus', to: entryRef('minus') }, makeCtx())).toBe(data);
  });
});

describe('archiveEntry with a live plan', () => {
  it('ends the plan in the same command; the undo snapshot restores both', () => {
    const before = withPlan();
    const snapshot = structuredClone(before);
    const out = run(archiveEntry, before, { id: 'minus' });
    expect(entryIn(out, 'minus').archivedAt).toBe(NOW_ISO);
    const p = planIn(out, 'p');
    expect(p).toMatchObject({ status: 'ended', endedAt: NOW_ISO, updatedAt: NOW_ISO });
    expect(p).not.toHaveProperty('reviewOn');
    expect(validateAppData(JSON.parse(JSON.stringify(out)))).toEqual(out);
    // Undo restores the document from before the command.
    const restored = validateAppData(JSON.parse(JSON.stringify(snapshot)));
    expect(entryIn(restored, 'minus').archivedAt).toBeUndefined();
    expect(livePlanFor(restored, 'minus')?.id).toBe('p');
  });

  it('ends it while re-anchoring dependents too', () => {
    const data = { ...withPlan(), habits: { m1: makeHabit({ id: 'm1', anchor: entryRef('minus') }) } };
    const out = run(archiveEntry, data, { id: 'minus', reanchorTo: entryRef('e1') });
    expect(habitIn(out, 'm1').anchor).toEqual(entryRef('e1'));
    expect(planIn(out, 'p').status).toBe('ended');
  });

  it('leaves ended plans, other entries’ plans and plans that use the entry as their cue alone', () => {
    const data = scene([
      makePlan({ id: 'old', entryId: 'minus', status: 'ended', endedAt: '2026-10-01T00:00:00.000Z', reviewOn: undefined }),
      makePlan({ id: 'cued', entryId: 'later', cue: { precedingEntryId: 'minus', feelings: [] } }),
    ]);
    const out = run(archiveEntry, data, { id: 'minus' });
    expect(planIn(out, 'old')).toEqual(planIn(data, 'old'));
    expect(planIn(out, 'cued')).toEqual(planIn(data, 'cued'));
    expect(planIn(out, 'pOther')).toEqual(planIn(data, 'pOther'));
  });
});

describe('createHabitFromDraft from a plan', () => {
  it('links the new habit as the live plan’s replacement', () => {
    const out = run(createHabitFromDraft, withPlan(), { draft: completeDraft({ breakPlanId: 'p' }), id: 'h-new' });
    expect(planIn(out, 'p')).toMatchObject({ replacementHabitId: 'h-new', updatedAt: NOW_ISO });
    expect(habitIn(out, 'h-new').anchor).toEqual(entryRef('e1'));
  });

  it('acks a due two-slips check in the same update: the replacement is a way the check offers to adjust', () => {
    const data = withPlan({ events: [slipEvent(back(1)), slipEvent(TODAY)] });
    expect(slipCheckDue(planIn(data, 'p'), entryIn(data, 'minus'), TODAY)).toBe(true);
    const out = run(createHabitFromDraft, data, { draft: completeDraft({ breakPlanId: 'p' }), id: 'h-new' });
    expect(planIn(out, 'p')).toMatchObject({ replacementHabitId: 'h-new', slipCheckAckOn: TODAY, updatedAt: NOW_ISO });
    expect(slipCheckDue(planIn(out, 'p'), entryIn(out, 'minus'), TODAY)).toBe(false);
  });

  it('leaves the ack alone when no check is due', () => {
    for (const over of [{ events: [slipEvent(TODAY)] }, { events: [slipEvent(back(2)), slipEvent(back(1))], slipCheckAckOn: back(1) }]) {
      const data = withPlan(over);
      const out = run(createHabitFromDraft, data, { draft: completeDraft({ breakPlanId: 'p' }), id: 'h-new' });
      expect(planIn(out, 'p').slipCheckAckOn).toBe(planIn(data, 'p').slipCheckAckOn);
      expect(planIn(out, 'p').replacementHabitId).toBe('h-new');
    }
  });

  it('ignores an ended or missing plan', () => {
    const data = ended();
    const out = run(createHabitFromDraft, data, { draft: completeDraft({ breakPlanId: 'p' }), id: 'h-new' });
    expect(planIn(out, 'p')).toEqual(planIn(data, 'p'));
    const missing = run(createHabitFromDraft, withPlan(), { draft: completeDraft({ breakPlanId: 'nope' }), id: 'h-new' });
    expect(missing.breakPlans).toEqual(withPlan().breakPlans);
    expect(habitIn(missing, 'h-new')).toBeDefined();
  });

  it('never anchors on the entry with the live plan', () => {
    const draft = completeDraft({ anchor: entryRef('minus'), breakPlanId: 'p' });
    expect(failure(() => run(createHabitFromDraft, withPlan(), { draft }))).toEqual({
      code: 'ANCHOR_NOT_ELIGIBLE',
      detail: { anchor: entryRef('minus'), reason: 'breakPlan' },
    });
  });
});

describe('text length', () => {
  /** `tag`, then more than MAX_TEXT emoji, between spaces: what a paste past an input's cap could send. */
  const long = (tag: string) => `  ${tag}${'😀'.repeat(MAX_TEXT)}  `;
  /** The same text as stored: trimmed and cut after MAX_TEXT code points, never inside an emoji. */
  const cut = (tag: string) => `${tag}${'😀'.repeat(MAX_TEXT - Array.from(tag).length)}`;

  it('createBreakPlan cuts every text it stores to MAX_TEXT code points', () => {
    const out = run(createBreakPlan, scene(), {
      draft: makeBreakDraft({
        people: long('p'),
        need: 'other',
        needNote: long('n'),
        hide: [long('h')],
        block: [long('b')],
        statementText: long('s'),
        unattractive: { reframe: long('r'), pointAndCall: long('c') },
        unsatisfying: { partner: long('a'), consequence: long('q') },
      }),
    });
    expect(planIn(out, 'id-1')).toMatchObject({
      cue: { people: cut('p') },
      needNote: cut('n'),
      invisible: [{ text: cut('h') }],
      difficult: [{ text: cut('b') }],
      statement: { kind: 'iAmNot', text: cut('s') },
      unattractive: { reframe: cut('r'), pointAndCall: cut('c') },
      unsatisfying: { partner: cut('a'), consequence: cut('q') },
    });
  });

  it('updateBreakPlan, addPlanTask and logSlip cut their texts, and a duplicate is found by the cut text', () => {
    const a = run(updateBreakPlan, withPlan(), {
      id: 'p',
      patch: { cue: { feelings: [], people: long('p') }, statement: { kind: 'iAm', text: long('s') }, unsatisfying: { partner: long('a') } },
    });
    expect(planIn(a, 'p')).toMatchObject({ cue: { people: cut('p') }, statement: { text: cut('s') }, unsatisfying: { partner: cut('a') } });
    const b = run(addPlanTask, a, { planId: 'p', lever: 'hide', text: long('t'), id: 't' });
    expect(planIn(b, 'p').invisible.find((t) => t.id === 't')?.text).toBe(cut('t'));
    expect(failure(() => run(addPlanTask, b, { planId: 'p', lever: 'block', text: `${long('t')}more` }))).toEqual({
      code: 'INVALID_INPUT',
      detail: { reason: 'duplicate' },
    });
    const slip = run(logSlip, b, { planId: 'p', cueNote: long('n') });
    expect(planIn(slip, 'p').events.find((e) => e.type === 'slip')?.cueNote).toBe(cut('n'));
  });
});

describe('purity', () => {
  it('never mutates the input, keeps rev and updatedAt for the store, and each result reloads', () => {
    const data = withPlan({ events: [slipEvent(back(1))], reviewOn: TODAY });
    const before = JSON.stringify(data);
    const results = [
      logAvoided(deepFreeze(data), { planId: 'p' }, makeCtx()),
      logSlip(data, { planId: 'p', cueNote: 'x' }, makeCtx()),
      recordPlanReview(data, { planId: 'p', helped: 'hide' }, makeCtx()),
      snoozePlanReview(data, { planId: 'p' }, makeCtx()),
      addPlanTask(data, { planId: 'p', lever: 'block', text: 'y' }, makeCtx()),
      endBreakPlan(data, { id: 'p' }, makeCtx()),
    ];
    expect(JSON.stringify(data)).toBe(before);
    for (const out of results) {
      expect(out).not.toBe(data);
      expect(out.rev).toBe(data.rev);
      expect(out.updatedAt).toBe(data.updatedAt);
      expect(validateAppData(JSON.parse(JSON.stringify(out)))).toEqual(out);
    }
  });
});
