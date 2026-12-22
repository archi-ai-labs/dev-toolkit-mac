import { describe, expect, it } from 'vitest';
import * as breakCommands from '../domain/breakCommands';
import * as commands from '../domain/commands';
import * as reflectCommands from '../domain/reflectCommands';
import v1 from '../domain/__fixtures__/v1.sample.json';
import * as core from './nepCore';

const NOW = '2026-12-20T14:00:00Z';
let n = 0;
(globalThis as { NepHost?: { uuid: () => string } }).NepHost = {
  uuid: () => `00000000-0000-4000-8000-${String(++n).padStart(12, '0')}`,
};

const parse = (s: string) => JSON.parse(s) as Record<string, any>;
const demoDoc = () => JSON.stringify(parse(core.demo(NOW)).data);

describe('nepCore', () => {
  it('lists every exported command and nothing else', () => {
    // Source of truth: each module's `export const x: Command<…>` (and appendLevel's two).
    const exported = [commands, breakCommands, reflectCommands]
      .flatMap((m) => Object.entries(m))
      .filter(([, v]) => typeof v === 'function')
      .map(([k]) => k);
    const names: string[] = JSON.parse(core.commandNames());
    for (const name of names) expect(exported).toContain(name);
    const helpers = new Set(['appendUnder', 'endedPlan', 'slipCheckAcked']);
    const missing = exported.filter((k) => !names.includes(k) && !helpers.has(k));
    expect(missing).toEqual([]);
  });

  it('makes an empty document the loader accepts', () => {
    const e = parse(core.empty(NOW));
    expect(e.ok).toBe(true);
    expect(parse(core.load(JSON.stringify(e.data))).ok).toBe(true);
  });

  it('migrates an old document and says so', () => {
    const r = parse(core.load(JSON.stringify(v1)));
    expect(r.ok).toBe(true);
    expect(r.migrated).toBe(true);
  });

  it('refuses what is not a document, with the domain code', () => {
    expect(parse(core.load('{}'))).toMatchObject({ ok: false, code: 'INVALID_INPUT' });
    expect(parse(core.load('not json'))).toMatchObject({ ok: false, code: 'INTERNAL' });
  });

  it('runs a command and stamps rev and updatedAt like the web store', () => {
    const doc = demoDoc();
    const before = JSON.parse(doc);
    const habit = parse(core.today(doc, NOW)).habits[0];
    const r = parse(core.run(doc, 'pauseHabit', JSON.stringify({ id: habit.id }), NOW));
    expect(r).toMatchObject({ ok: true, changed: true });
    expect(r.data.habits[habit.id].lifecycle).toBe('paused');
    expect(r.data.rev).toBe(before.rev + 1);
    expect(r.data.updatedAt).toBe(new Date(NOW).toISOString());
  });

  it('runs on the document it is handed, so a later command sees the earlier one', () => {
    const doc = demoDoc();
    const habit = parse(core.today(doc, NOW)).habits[0];
    const paused = JSON.stringify(parse(core.run(doc, 'pauseHabit', JSON.stringify({ id: habit.id }), NOW)).data);
    const again = parse(core.run(paused, 'resumeHabit', JSON.stringify({ id: habit.id }), NOW));
    expect(again).toMatchObject({ ok: true, changed: true });
    expect(again.data.habits[habit.id].lifecycle).toBe('active');
  });

  it('turns domain errors and unknown names into results, never throws', () => {
    const doc = demoDoc();
    expect(parse(core.run(doc, 'pauseHabit', '{"id":"x"}', NOW))).toMatchObject({ ok: false, code: 'NOT_FOUND' });
    expect(parse(core.run(doc, 'toString', '{}', NOW))).toMatchObject({ ok: false, code: 'UNKNOWN_COMMAND' });
    expect(parse(core.run(doc, '__proto__', '{}', NOW))).toMatchObject({ ok: false, code: 'UNKNOWN_COMMAND' });
    expect(parse(core.run(doc, 'pauseHabit', 'nope', NOW))).toMatchObject({ ok: false, code: 'INTERNAL' });
  });

  it('describes today and the identities for the chat', () => {
    const doc = demoDoc();
    const t = parse(core.today(doc, NOW));
    expect(t.ok).toBe(true);
    expect(t.habits.length).toBeGreaterThan(0);
    expect(t.habits[0]).toEqual(
      expect.objectContaining({ text: expect.any(String), after: expect.any(String), today: expect.any(String) }),
    );
    const ids = parse(core.identities(doc, NOW));
    expect(ids.identities.map((i: { statement: string }) => i.statement)).toContain('đọc sách');
  });

  it('lists the day in order: every live habit once, with the time it gets and the next one', () => {
    const doc = demoDoc();
    const t = parse(core.today(doc, NOW));
    const ids = t.habits.map((h: { id: string }) => h.id);
    expect(t.day.map((d: { id: string }) => d.id).sort()).toEqual([...ids].sort());
    const timed = t.day.filter((d: { atMin?: number }) => d.atMin !== undefined);
    expect(timed.length).toBeGreaterThan(0);
    for (const d of timed) expect(d.past).toBe(d.atMin < t.nowMin);
    expect(t.habits.find((h: { id: string }) => h.id === t.next)?.today).toBe('pending');
  });

  it('gives each habit its last seven days, oldest first, today last', () => {
    const doc = demoDoc();
    const t = parse(core.today(doc, NOW));
    for (const h of t.habits) {
      expect(h.week).toHaveLength(7);
      expect(h.week[6]).toBe(h.today);
    }
    const habit = t.habits[0];
    const logged = parse(core.run(doc, 'logDay', JSON.stringify({ habitId: habit.id, date: t.today, status: 'done' }), NOW));
    expect(parse(core.today(JSON.stringify(logged.data), NOW)).habits[0].week[6]).toBe('done');
  });
});
