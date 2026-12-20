// Seeded random sequences of plan commands over several weeks: the invariants SPEC §13.6 states hold
// after every step (events sorted, at most 20 avoidances and one slip a day, notes only on slips, status
// fields consistent), and the document reloads unchanged at the end.
import { describe, expect, it } from 'vitest';
import {
  ackSlipCheck,
  addPlanTask,
  clearSlip,
  completePlanTask,
  endBreakPlan,
  logAvoided,
  logSlip,
  recordPlanReview,
  removePlanTask,
  snoozePlanReview,
  uncompletePlanTask,
  unlogAvoided,
} from './breakCommands';
import { avoidedOn, planRow, slipCheckDue } from './breakPlan';
import { archiveEntry, createBreakPlan } from './commands';
import { isDomainError } from './errors';
import { hm, makeBreakDraft, makeCtx, makeData, makeEntry, sleep, wake } from './testFactories';
import { addDays } from './time';
import type { AppData, Command } from './types';
import { validateAppData } from './validation';

function rng(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
}

const base = () =>
  makeData({
    entries: [
      wake(),
      makeEntry({ id: 'e1', order: 2000, label: 'Pha cà phê', timeMin: hm(7), rating: '+' }),
      makeEntry({ id: 'minus', order: 3000, label: 'Lướt điện thoại', timeMin: hm(7, 10), rating: '-', schedule: { kind: 'weekdays' } }),
      sleep(),
    ],
  });

describe('fuzz: plan invariants under random command sequences', () => {
  it('events sorted, caps hold, status fields consistent, round trip validates', () => {
    for (let seed = 1; seed <= 25; seed++) {
      const r = rng(seed);
      const start = '2026-09-01';
      let data: AppData = createBreakPlan(base(), { draft: makeBreakDraft({ block: ['Đăng xuất'] }), id: 'p' }, makeCtx({ today: start, now: `${start}T03:00:00.000Z` }));
      let day = 0;
      let ms = 0;
      for (let step = 0; step < 400; step++) {
        if (r() < 0.08) day++;
        const today = addDays(start, day);
        ms += 1000;
        const now = new Date(Date.parse(`${today}T01:00:00.000Z`) + ms).toISOString();
        const ctx = makeCtx({ today, now, newId: () => `n${seed}-${step}` });
        const plan = data.breakPlans.p;
        const tasks = plan ? [...plan.invisible, ...plan.difficult] : [];
        const t = tasks[Math.floor(r() * tasks.length)];
        const ops: [Command<never>, unknown][] = [
          [logAvoided as Command<never>, { planId: 'p' }],
          [logAvoided as Command<never>, { planId: 'p' }],
          [logAvoided as Command<never>, { planId: 'p' }],
          [unlogAvoided as Command<never>, { planId: 'p' }],
          [logSlip as Command<never>, { planId: 'p', cueNote: r() < 0.5 ? 'mệt' : undefined }],
          [clearSlip as Command<never>, { planId: 'p' }],
          [ackSlipCheck as Command<never>, { planId: 'p' }],
          [recordPlanReview as Command<never>, { planId: 'p' }],
          [snoozePlanReview as Command<never>, { planId: 'p' }],
          [addPlanTask as Command<never>, { planId: 'p', lever: 'hide', text: `t${step}` }],
          [completePlanTask as Command<never>, { planId: 'p', taskId: t?.id ?? 'x' }],
          [uncompletePlanTask as Command<never>, { planId: 'p', taskId: t?.id ?? 'x' }],
          [removePlanTask as Command<never>, { planId: 'p', taskId: t?.id ?? 'x' }],
        ];
        if (r() < 0.002) ops.push([endBreakPlan as Command<never>, { id: 'p' }]);
        if (r() < 0.002) ops.push([archiveEntry as Command<never>, { id: 'minus' }]);
        const [cmd, input] = ops[Math.floor(r() * ops.length)] as [Command<never>, never];
        try {
          data = cmd(data, input, ctx);
        } catch (e) {
          if (!isDomainError(e)) throw e;
        }
        const p = data.breakPlans.p;
        if (!p) throw new Error('lost plan');
        // sorted
        for (let i = 1; i < p.events.length; i++) {
          const a = p.events[i - 1]!;
          const b = p.events[i]!;
          expect(a.date < b.date || (a.date === b.date && a.at <= b.at)).toBe(true);
        }
        expect(avoidedOn(p, today)).toBeLessThanOrEqual(20);
        expect(p.events.filter((e) => e.type === 'slip' && e.date === today).length).toBeLessThanOrEqual(1);
        expect(p.events.every((e) => e.type === 'slip' || e.cueNote === undefined)).toBe(true);
        expect(p.status === 'active' ? p.reviewOn !== undefined && p.endedAt === undefined : p.reviewOn === undefined && p.endedAt !== undefined).toBe(true);
        expect(p.invisible.length + p.difficult.length).toBeGreaterThan(0);
        const row = planRow(data, p, today);
        expect(row.recent).toBe(row.strokes.length);
        void slipCheckDue(p, data.entries.minus, today);
      }
      const reloaded = validateAppData(JSON.parse(JSON.stringify(data)));
      expect(reloaded.breakPlans).toEqual(data.breakPlans);
    }
  }, 120_000);
});
