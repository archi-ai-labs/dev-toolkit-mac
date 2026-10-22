// A plan built through every break-plan command, the demo and a v1 backup survive export -> import
// (makeBackup, parseBackup) and a reload (validateAppData) unchanged. SPEC §13.3.
import { describe, expect, it } from 'vitest';
import { appData, byId, entry, habit, identity } from './__fixtures__/builders';
import {
  addPlanTask,
  ackSlipCheck,
  archiveEntry,
  completePlanTask,
  createBreakPlan,
  createHabitFromDraft,
  endBreakPlan,
  logAvoided,
  logSlip,
  recordPlanReview,
  retireHabit,
} from './commands';
import { migrate } from './migrations';
import { makeDemoData } from './seed';
import type { AppData, BreakDraft, Ctx, HabitDraft } from './types';
import { makeBackup, parseBackup, validateAppData } from './validation';

let n = 0;
const ctxAt = (now: string, today: string): Ctx => ({ now, today, nowMin: 480, tzOffsetMin: 420, newId: () => `id${++n}` });

function base(): AppData {
  const b = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'giữ sức khỏe' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000, rating: '=' }),
      entry('e0', { label: 'Pha cà phê', timeMin: 400, order: 1500, rating: '=' }),
      entry('e1', { label: 'Lướt điện thoại trên giường', timeMin: 410, order: 2000, rating: '-' }),
      entry('e2', { label: 'Xem YouTube', timeMin: 1200, order: 3000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(habit('h0', { anchor: { type: 'entry', id: 'e0' } })),
    progress: { ...b.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

const roundTrip = (d: AppData): AppData => {
  const r = parseBackup(JSON.stringify(makeBackup(d, '2026-10-22T01:00:00.000Z', 'test')));
  if (!r.ok) throw new Error(`backup rejected: ${r.reason}`);
  return r.data;
};

describe('export -> import keeps every plan field', () => {
  it('a plan built through every command survives the backup round trip unchanged', () => {
    const c = ctxAt('2026-10-15T01:00:00.000Z', '2026-10-15');
    const draft: BreakDraft = {
      entryId: 'e1',
      identityId: 'i1',
      precedingEntryId: 'wake',
      feelings: ['tired', 'bored'],
      people: 'một mình',
      need: 'other',
      needNote: 'cho có việc trong tay',
      hide: ['Chuyển cục sạc ra khỏi phòng ngủ'],
      block: ['Đăng xuất mạng xã hội'],
      statementKind: 'iAmNot',
      statementText: 'lướt điện thoại trên giường',
      unattractive: { reframe: 'Dậy nhẹ đầu', pointAndCall: 'Mình sắp lướt' },
      unsatisfying: { partner: 'Lan', consequence: 'rửa bát' },
      startedAt: c.now,
    };
    let d = createBreakPlan(base(), { draft, id: 'bp1' }, c);
    d = addPlanTask(d, { planId: 'bp1', lever: 'hide', text: 'Để điện thoại ngoài phòng khách' }, c);
    const t1 = d.breakPlans.bp1?.invisible[0]?.id ?? '';
    d = completePlanTask(d, { planId: 'bp1', taskId: t1 }, ctxAt('2026-10-15T12:00:00.000Z', '2026-10-15'));
    d = logAvoided(d, { planId: 'bp1' }, ctxAt('2026-10-16T00:10:00.000Z', '2026-10-16'));
    d = logSlip(d, { planId: 'bp1', cueNote: 'vừa tắt báo thức' }, ctxAt('2026-10-17T00:10:00.000Z', '2026-10-17'));
    d = logSlip(d, { planId: 'bp1', cueNote: 'mệt' }, ctxAt('2026-10-18T00:10:00.000Z', '2026-10-18'));
    d = ackSlipCheck(d, { planId: 'bp1' }, ctxAt('2026-10-18T00:20:00.000Z', '2026-10-18'));
    d = recordPlanReview(d, { planId: 'bp1', helped: 'hide', cue: 'less' }, ctxAt('2026-10-22T00:10:00.000Z', '2026-10-22'));
    const hd: HabitDraft = {
      mode: 'create',
      anchor: { type: 'entry', id: 'e0' },
      identity: { existingId: 'i1' },
      behavior: 'Uống một cốc nước',
      twoMinute: 'Rót một cốc nước',
      schedule: { kind: 'daily' },
      location: 'bếp',
      laws: {},
      dismissed: [],
      breakPlanId: 'bp1',
      startedAt: c.now,
    };
    d = createHabitFromDraft(d, { draft: hd, id: 'hr' }, ctxAt('2026-10-22T00:20:00.000Z', '2026-10-22'));
    expect(d.breakPlans.bp1?.replacementHabitId).toBe('hr');
    d = retireHabit(d, { id: 'hr' }, ctxAt('2026-10-22T00:30:00.000Z', '2026-10-22'));
    // A second plan, ended, and a third one ended by archiving its entry.
    d = createBreakPlan(d, { draft: { ...draft, entryId: 'e2', precedingEntryId: 'e1', need: 'rest', needNote: undefined }, id: 'bp2' }, c);
    d = endBreakPlan(d, { id: 'bp2' }, ctxAt('2026-10-21T00:00:00.000Z', '2026-10-21'));
    d = archiveEntry(d, { id: 'e1' }, ctxAt('2026-10-22T01:00:00.000Z', '2026-10-22'));

    // The fields this release added: the slip the check was acked on, and the time of a review.
    expect(d.breakPlans.bp1?.slipCheckAckOn).toBe('2026-10-18');
    expect(d.breakPlans.bp1?.reviews.at(-1)?.at).toBe('2026-10-22T00:10:00.000Z');
    expect(roundTrip(d).breakPlans).toEqual(d.breakPlans);
    expect(validateAppData(JSON.parse(JSON.stringify(d))).breakPlans).toEqual(d.breakPlans);
  });

  it('the demo profile validates unchanged (a reload in the demo does not rewrite P1/P2)', () => {
    let k = 0;
    const demo = makeDemoData('2026-10-22', () => `d${++k}`, '2026-10-22T00:40:00.000Z');
    expect(validateAppData(JSON.parse(JSON.stringify(demo)))).toEqual(demo);
    expect(roundTrip(demo).breakPlans).toEqual(demo.breakPlans);
  });

  it('a v1 backup file (format 1, schemaVersion 1) imports with every v1 record intact', () => {
    const v1 = { ...JSON.parse(JSON.stringify(base())), schemaVersion: 1 } as Record<string, unknown>;
    delete v1.breakPlans;
    const file = JSON.stringify({ kind: 'nep-backup', format: 1, appVersion: '1.0.0', exportedAt: '2026-10-01T00:00:00.000Z', data: v1 });
    const r = parseBackup(file);
    expect(r.ok).toBe(true);
    if (r.ok) expect({ ...r.data, breakPlans: undefined }).toEqual({ ...migrate({ ...v1 }), breakPlans: undefined });
  });
});
