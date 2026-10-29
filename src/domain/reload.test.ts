import { describe, expect, it } from 'vitest';
import * as C from './commands';
import { isDomainError } from './errors';
import { makeDemoData } from './seed';
import { MAX_TEXT } from './textLimit';
import { addDays } from './time';
import type { AppData, BreakFeeling, BreakLever, BreakNeed, Ctx, HabitDraft, Schedule } from './types';
import { makeBackup, parseBackup, validateAppData } from './validation';
import { emptyData } from './empty';

// Every document the commands produce must load again after a reload (JSON round trip, then
// validateAppData); otherwise the next launch shows the recovery screen. Seeded random command
// sequences over the demo data and over a fresh day, including inputs the UI never sends.

function rng(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
}

const TODAY = '2026-10-22';
let n = 0;
const ctx: Ctx = { now: '2026-10-22T00:30:00.000Z', today: TODAY, nowMin: 450, tzOffsetMin: 420, newId: () => `id${++n}` };

function roundTrip(d: AppData): void {
  validateAppData(JSON.parse(JSON.stringify(d)));
}

describe('documents produced by commands always reload', () => {
  for (const seed of [1, 2, 3, 4, 5]) {
    it(`random command sequence ${seed}`, () => {
      const r = rng(seed);
      const pick = <T>(xs: readonly T[]): T | undefined => xs[Math.floor(r() * xs.length)];
      let data: AppData = seed % 2 ? makeDemoData(TODAY, ctx.newId, ctx.now) : C.createBookends(emptyData(ctx.now), {}, ctx);
      roundTrip(data);
      const texts = ['Đọc', '  ', 'Chạy bộ 5 phút', 'x'.repeat(300), 'Uống nước'];
      const schedules: Schedule[] = [
        { kind: 'daily' },
        { kind: 'weekdays' },
        { kind: 'weekends' },
        { kind: 'custom', days: [1, 3] },
        { kind: 'custom', days: [] as never },
      ];
      let applied = 0;
      let planApplied = 0;
      for (let step = 0; step < 800; step++) {
        const entries = Object.values(data.entries);
        const habits = Object.values(data.habits);
        const idents = Object.values(data.identities);
        const e = pick(entries);
        const h = pick(habits);
        const plans = Object.values(data.breakPlans);
        const livePlans = plans.filter((x) => x.status === 'active');
        // Mostly a live plan: ended plans refuse every command, which tests little.
        const p = r() < 0.85 && livePlans.length > 0 ? pick(livePlans) : pick(plans);
        const task = pick([...(p?.invisible ?? []), ...(p?.difficult ?? [])]);
        // Now and then an unknown code, which must be refused rather than stored.
        const feelings = [
          ...(['tired', 'bored', 'stressed', 'anxious', 'lonely', 'neutral'] as BreakFeeling[]).filter(() => r() < 0.3),
          ...(r() < 0.05 ? ['Mệt' as BreakFeeling] : []),
        ];
        const need = r() < 0.05 ? ('sleep' as BreakNeed) : pick(['stress', 'rest', 'entertainment', 'connection', 'avoidance', 'other', undefined] as (BreakNeed | undefined)[]);
        const lever = pick(['hide', 'attract', 'block', 'contract', 'unsure', undefined] as (BreakLever | 'unsure' | undefined)[]);
        const date = addDays(TODAY, -Math.floor(r() * 10));
        const ops: (() => AppData)[] = [
          () => C.addEntry(data, { label: pick(texts) ?? 'a', afterId: e?.id, timeMin: r() < 0.5 ? Math.floor(r() * 1440) : undefined, durationMin: r() < 0.3 ? r() * 1500 : undefined }, ctx),
          () => C.updateEntry(data, { id: e?.id ?? '', patch: { timeMin: r() < 0.3 ? undefined : Math.floor(r() * 1440), location: pick(texts), ratingNote: pick(texts), schedule: pick(schedules) } }, ctx),
          () => C.moveEntry(data, { id: e?.id ?? '', dir: r() < 0.5 ? 'up' : 'down' }, ctx),
          () => C.placeEntryByTime(data, { id: e?.id ?? '' }, ctx),
          () => C.rateEntry(data, { id: e?.id ?? '', rating: pick(['+', '-', '=', null] as const) ?? null, note: pick(texts) }, ctx),
          () => C.archiveEntry(data, { id: e?.id ?? '', reanchorTo: r() < 0.5 && pick(entries) ? { type: 'entry', id: pick(entries)?.id ?? '' } : undefined }, ctx),
          () => C.upsertIdentity(data, { statement: pick(texts) ?? 'a', desiredOutcome: pick(texts) }, ctx),
          () => C.archiveIdentity(data, { id: pick(idents)?.id ?? '' }, ctx),
          () => C.restoreIdentity(data, { id: pick(idents)?.id ?? '' }, ctx),
          () => {
            const draft: HabitDraft = {
              mode: 'create',
              anchor: r() < 0.7 ? { type: 'entry', id: e?.id ?? '' } : { type: 'habit', id: h?.id ?? '' },
              identity: r() < 0.5 && idents[0] ? { existingId: idents[0].id } : { statement: pick(texts) ?? 'a', desiredOutcome: pick(texts) },
              behavior: pick(texts),
              twoMinute: pick(texts),
              location: pick(texts),
              schedule: pick(schedules),
              ...(r() < 0.3 ? { timeMin: Math.floor(r() * 1440) } : {}),
              laws: {
                ...(r() < 0.5 ? { motive: pick(texts) ?? '' } : {}),
                ...(r() < 0.5 ? { obvious: { cue: pick(texts) ?? '' } } : {}),
                ...(r() < 0.5 ? { easy: { prep: pick(texts) ?? '', ...(e && r() < 0.5 ? { attachToEntryId: e.id } : {}) } } : {}),
                ...(r() < 0.5 ? { attractive: r() < 0.5 ? { kind: 'bundle' as const, wanted: pick(texts) ?? '' } : { kind: 'reframe' as const, text: pick(texts) ?? '' } } : {}),
                ...(r() < 0.5 ? { satisfying: { reward: pick(texts) ?? '' } } : {}),
              },
              dismissed: [],
              startedAt: ctx.now,
            };
            return C.createHabitFromDraft(data, { draft }, ctx);
          },
          () => C.updateHabit(data, { id: h?.id ?? '', patch: { behavior: pick(texts), location: pick(texts), ...(r() < 0.5 ? { timeMin: undefined } : { timeMin: Math.floor(r() * 1440) }), ...(r() < 0.3 ? { laws: { easy: { prep: pick(texts) ?? '' }, obvious: { cue: pick(texts) ?? '' } } } : {}) } }, ctx),
          () => C.editCurrentLevel(data, { id: h?.id ?? '', text: pick(texts) ?? '' }, ctx),
          () => C.logDay(data, { habitId: h?.id ?? '', date, status: pick(['done', 'skipped', 'missed'] as const) ?? 'done', size: pick(['twoMinute', 'more'] as const), reason: pick(['sick', 'rest', 'travel', 'other'] as const) }, ctx),
          () => C.clearDay(data, { habitId: h?.id ?? '', date }, ctx),
          () => C.setSize(data, { habitId: h?.id ?? '', date, size: pick(['twoMinute', 'more'] as const) ?? 'more' }, ctx),
          () => C.shrinkHabit(data, { id: h?.id ?? '', text: pick(texts) ?? '' }, ctx),
          () => C.levelUpHabit(data, { id: h?.id ?? '', text: pick(texts) ?? '' }, ctx),
          () => C.changeSchedule(data, { id: h?.id ?? '', schedule: pick(schedules) ?? { kind: 'daily' } }, ctx),
          () => C.reanchorHabit(data, { id: h?.id ?? '', anchor: r() < 0.5 ? { type: 'entry', id: e?.id ?? '' } : { type: 'habit', id: pick(habits)?.id ?? '' } }, ctx),
          () => C.pauseHabit(data, { id: h?.id ?? '' }, ctx),
          () => C.resumeHabit(data, { id: h?.id ?? '' }, ctx),
          () => C.retireHabit(data, { id: h?.id ?? '' }, ctx),
          () => C.addTask(data, { habitId: h?.id ?? '', text: pick(texts) ?? '', lever: pick(['obvious', 'easy'] as const) ?? 'easy' }, ctx),
          () => C.completeTask(data, { habitId: h?.id ?? '', taskId: pick(h?.tasks ?? [])?.id ?? '' }, ctx),
          () => C.uncompleteTask(data, { habitId: h?.id ?? '', taskId: pick(h?.tasks ?? [])?.id ?? '' }, ctx),
          () => C.ackRhythm(data, { habitId: h?.id ?? '' }, ctx),
          () => C.finishListing(data, {}, ctx),
          () => C.finishRating(data, {}, ctx),
          () => C.completeOnboarding(data, {}, ctx),
          () => C.dismissBackfill(data, {}, ctx),
          () => C.markExported(data, {}, ctx),
          () => C.updateSettings(data, { dayStartMin: Math.floor(r() * 1440), backfillDays: Math.floor(r() * 30) }, ctx),
          // ----- break plans (v1.1) -----
          () =>
            C.createBreakPlan(
              data,
              {
                draft: {
                  // Mostly a '−' entry, the only kind a plan starts on: with the demo's working-day rows
                  // a random entry rarely is one, and plan commands went untried.
                  entryId: (r() < 0.6 ? pick(entries.filter((x) => x.rating === '-')) : e)?.id ?? '',
                  ...(r() < 0.5 && idents[0] ? { identityId: pick(idents)?.id ?? '' } : {}),
                  ...(r() < 0.5 ? { precedingEntryId: pick(entries)?.id ?? '' } : {}),
                  feelings,
                  ...(r() < 0.5 ? { people: pick(texts) } : {}),
                  ...(need ? { need } : {}),
                  ...(r() < 0.5 ? { needNote: pick(texts) } : {}),
                  hide: texts.filter(() => r() < 0.4),
                  block: texts.filter(() => r() < 0.3),
                  statementKind: r() < 0.5 ? 'iAm' : 'iAmNot',
                  ...(r() < 0.5 ? { statementText: pick(texts) } : {}),
                  ...(r() < 0.5 ? { unattractive: { reframe: pick(texts), pointAndCall: pick(texts) } } : {}),
                  ...(r() < 0.5 ? { unsatisfying: { partner: pick(texts), consequence: pick(texts) } } : {}),
                  startedAt: ctx.now,
                },
              },
              ctx,
            ),
          () =>
            C.updateBreakPlan(
              data,
              {
                id: p?.id ?? '',
                patch: {
                  ...(r() < 0.3 ? { identityId: r() < 0.3 ? undefined : pick(idents)?.id } : {}),
                  ...(r() < 0.3 ? { statement: r() < 0.3 ? undefined : { kind: 'iAm' as const, text: pick(texts) ?? '' } } : {}),
                  ...(r() < 0.3 ? { cue: { feelings, ...(r() < 0.5 ? { precedingEntryId: pick(entries)?.id } : {}), people: pick(texts) } } : {}),
                  ...(r() < 0.3 ? { need } : {}),
                  ...(r() < 0.3 ? { needNote: pick(texts) } : {}),
                  ...(r() < 0.3 ? { unattractive: r() < 0.3 ? undefined : { reframe: pick(texts) } } : {}),
                  ...(r() < 0.3 ? { unsatisfying: r() < 0.3 ? undefined : { consequence: pick(texts) } } : {}),
                },
              },
              ctx,
            ),
          () => C.addPlanTask(data, { planId: p?.id ?? '', lever: r() < 0.5 ? 'hide' : 'block', text: pick(texts) ?? '' }, ctx),
          () => C.completePlanTask(data, { planId: p?.id ?? '', taskId: task?.id ?? '' }, ctx),
          () => C.uncompletePlanTask(data, { planId: p?.id ?? '', taskId: task?.id ?? '' }, ctx),
          () => C.removePlanTask(data, { planId: p?.id ?? '', taskId: task?.id ?? '' }, ctx),
          () => C.logAvoided(data, { planId: p?.id ?? '' }, ctx),
          () => C.logAvoided(data, { planId: p?.id ?? '' }, ctx),
          () => C.unlogAvoided(data, { planId: p?.id ?? '' }, ctx),
          () => C.logSlip(data, { planId: p?.id ?? '', ...(r() < 0.7 ? { cueNote: pick(texts) } : {}) }, ctx),
          () => C.clearSlip(data, { planId: p?.id ?? '' }, ctx),
          () => C.ackSlipCheck(data, { planId: p?.id ?? '' }, ctx),
          () =>
            C.recordPlanReview(
              data,
              { planId: p?.id ?? '', ...(lever ? { helped: lever } : {}), ...(r() < 0.5 ? { cue: pick(['present', 'less', 'gone'] as const) } : {}) },
              ctx,
            ),
          () => C.snoozePlanReview(data, { planId: p?.id ?? '' }, ctx),
          // Rarely: once a plan ends, every plan command refuses it.
          () => (r() < 0.15 ? C.endBreakPlan(data, { id: p?.id ?? '' }, ctx) : data),
          () => C.moveChildren(data, { entryId: e?.id ?? '', to: r() < 0.7 ? { type: 'entry', id: pick(entries)?.id ?? '' } : { type: 'habit', id: h?.id ?? '' } }, ctx),
        ];
        const op = pick(ops);
        if (!op) continue;
        let next: AppData;
        try {
          next = op();
        } catch (err) {
          if (isDomainError(err)) continue;
          throw err;
        }
        try {
          roundTrip(next);
        } catch (err) {
          throw new Error(`step ${step} op ${ops.indexOf(op)} produced an unloadable document: ${String((err as { detail?: unknown }).detail ?? err)}`);
        }
        if (next !== data) {
          applied++;
          if (next.breakPlans !== data.breakPlans) planApplied++;
        }
        data = next;
      }
      expect(applied).toBeGreaterThan(150);
      // The demo data starts with two live plans, so plan commands get real exercise there.
      if (seed % 2) expect(planApplied).toBeGreaterThan(20);
    });
  }
});

describe('documents brought in by a backup always reload', () => {
  it('a backup whose live plan starts on 9999-12-31 reloads after import', () => {
    const demo = makeDemoData(TODAY, ctx.newId, ctx.now);
    const live = Object.values(demo.breakPlans).find((p) => p.status === 'active');
    if (!live) throw new Error('the demo data has no live plan');
    // Without reviewOn, repairPlans derives it from startDate; 9999-12-31 + 7 days has a five-digit year.
    const { reviewOn: _dropped, ...plan } = { ...live, startDate: '9999-12-31' };
    const data: AppData = { ...demo, breakPlans: { ...demo.breakPlans, [plan.id]: plan } };
    const parsed = parseBackup(JSON.stringify(makeBackup(data, ctx.now, '1.2.0')));
    if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
    expect(parsed.data.breakPlans[plan.id]?.reviewOn).toBe('9999-12-31');
    roundTrip(parsed.data);
    // A backup made after the import imports again.
    expect(parseBackup(JSON.stringify(makeBackup(parsed.data, ctx.now, '1.2.0'))).ok).toBe(true);
  });
});

describe('documents typed at any length restore from their own backup', () => {
  it('stores every text at most MAX_TEXT code points long, so an import of its backup cuts nothing', () => {
    /** More than MAX_TEXT emoji after a tag that keeps the texts apart (tasks refuse a duplicate). */
    const long = (tag: string) => ` ${tag}${'😀'.repeat(MAX_TEXT)} `;
    let data = makeDemoData(TODAY, ctx.newId, ctx.now);
    const livePlanOn = (entryId: string) => Object.values(data.breakPlans).some((p) => p.entryId === entryId && p.status === 'active');
    const entry = Object.values(data.entries).find((e) => !e.role && !e.archivedAt && !livePlanOn(e.id));
    const habit = Object.values(data.habits).find((h) => h.lifecycle === 'active');
    const plan = Object.values(data.breakPlans).find((p) => p.status === 'active');
    if (!entry || !habit || !plan) throw new Error('the demo data lacks a free entry, a live habit or a live plan');
    const laws = {
      motive: long('motive'),
      obvious: { cue: long('cue') },
      attractive: { kind: 'bundle' as const, wanted: long('wanted') },
      easy: { prep: long('prep') },
      satisfying: { reward: long('reward') },
    };
    const steps: ((d: AppData) => AppData)[] = [
      (d) => C.addEntry(d, { label: long('label'), location: long('place'), afterId: entry.id }, ctx),
      (d) => C.updateEntry(d, { id: entry.id, patch: { label: long('Label'), location: long('Place'), ratingNote: long('note') } }, ctx),
      (d) => C.rateEntry(d, { id: entry.id, rating: '-', note: long('Note') }, ctx),
      (d) => C.upsertIdentity(d, { statement: long('statement'), desiredOutcome: long('outcome') }, ctx),
      (d) => {
        const draft: HabitDraft = {
          mode: 'create',
          anchor: { type: 'entry', id: entry.id },
          identity: { statement: long('Statement'), desiredOutcome: long('Outcome') },
          behavior: long('behavior'),
          twoMinute: long('two'),
          location: long('where'),
          schedule: { kind: 'daily' },
          laws,
          dismissed: [],
          startedAt: ctx.now,
        };
        return C.createHabitFromDraft(d, { draft }, ctx);
      },
      (d) => C.updateHabit(d, { id: habit.id, patch: { behavior: long('Behavior'), location: long('Where'), laws } }, ctx),
      (d) => C.editCurrentLevel(d, { id: habit.id, text: long('level') }, ctx),
      (d) => C.levelUpHabit(d, { id: habit.id, text: long('Level') }, ctx),
      (d) => C.addTask(d, { habitId: habit.id, text: long('task'), lever: 'easy' }, ctx),
      (d) =>
        C.createBreakPlan(
          d,
          {
            draft: {
              entryId: entry.id,
              feelings: ['tired'],
              people: long('people'),
              need: 'other',
              needNote: long('need'),
              hide: [long('hide')],
              block: [long('block')],
              statementKind: 'iAmNot',
              statementText: long('iAmNot'),
              unattractive: { reframe: long('reframe'), pointAndCall: long('call') },
              unsatisfying: { partner: long('partner'), consequence: long('consequence') },
              startedAt: ctx.now,
            },
          },
          ctx,
        ),
      (d) =>
        C.updateBreakPlan(
          d,
          {
            id: plan.id,
            patch: { statement: { kind: 'iAm', text: long('iAm') }, cue: { feelings: [], people: long('People') }, unsatisfying: { partner: long('Partner') } },
          },
          ctx,
        ),
      (d) => C.addPlanTask(d, { planId: plan.id, lever: 'hide', text: long('Hide') }, ctx),
      (d) => C.logSlip(d, { planId: plan.id, cueNote: long('slip') }, ctx),
      // A re-run copies the day's labels, the cut ones included.
      (d) => C.recordScorecardRun(d, {}, ctx),
    ];
    for (const step of steps) data = step(data);

    const typed = stringValues(data).filter((s) => s.includes('😀'));
    expect(typed.length).toBeGreaterThan(30);
    expect(typed.every((s) => Array.from(s).length === MAX_TEXT)).toBe(true);
    const parsed = parseBackup(JSON.stringify(makeBackup(data, ctx.now, '1.2.0')));
    if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
    expect(parsed.data).toEqual(validateAppData(JSON.parse(JSON.stringify(data))));
  });
});

/** Every string value in `v`, at any depth. */
function stringValues(v: unknown): string[] {
  if (typeof v === 'string') return [v];
  if (Array.isArray(v)) return v.flatMap(stringValues);
  if (typeof v === 'object' && v !== null) return Object.values(v).flatMap(stringValues);
  return [];
}
