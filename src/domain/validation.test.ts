import { describe, expect, it } from 'vitest';
import { DomainError } from './errors';
import { SCHEMA_VERSION, type AppData } from './types';
import { backupSummary, defaultProgress, defaultSettings, makeBackup, parseBackup, validateAppData } from './validation';

const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });
const sample = fixtures['./__fixtures__/v1.sample.json'];

type Json = Record<string, unknown>;

/** A deep copy of the v1 sample with `edit` applied. */
function variant(edit: (d: Json) => void = () => {}): Json {
  const d = structuredClone(sample) as Json;
  edit(d);
  return d;
}

/** Walks a dotted path ("entries.en-coffee.timeMin"; numeric parts index arrays). */
function at(root: Json, path: string): { parent: Json; key: string } {
  const parts = path.split('.');
  const key = parts.pop() ?? '';
  let cur: unknown = root;
  for (const p of parts) cur = (cur as Json)[p];
  return { parent: cur as Json, key };
}
const set = (path: string, value: unknown) => (d: Json) => {
  const { parent, key } = at(d, path);
  parent[key] = value;
};
const remove = (path: string) => (d: Json) => {
  const { parent, key } = at(d, path);
  delete parent[key];
};

function deepFreeze<T>(x: T): T {
  if (typeof x === 'object' && x !== null) {
    Object.values(x).forEach(deepFreeze);
    Object.freeze(x);
  }
  return x;
}

function failure(raw: unknown): { code: string; detail: unknown } {
  try {
    validateAppData(raw);
  } catch (e) {
    if (e instanceof DomainError) return { code: e.code, detail: e.detail };
    throw e;
  }
  throw new Error('expected validateAppData to throw');
}

describe('validateAppData', () => {
  it('accepts the v1 sample unchanged, as a fresh copy', () => {
    const out = validateAppData(sample);
    expect(out).toEqual(sample);
    expect(out).not.toBe(sample);
    expect(out.habits['hb-read']).not.toBe((sample as AppData).habits['hb-read']);
  });

  it('never mutates its input', () => {
    const frozen = deepFreeze(variant(remove('settings')));
    const before = JSON.stringify(frozen);
    expect(() => validateAppData(frozen)).not.toThrow();
    expect(JSON.stringify(frozen)).toBe(before);
  });

  it('fills defaults for missing optional fields', () => {
    const out = validateAppData(
      variant((d) => {
        remove('settings')(d);
        remove('breakPlans')(d);
        remove('progress.rhythmAck')(d);
      }),
    );
    expect(out.settings).toEqual(defaultSettings());
    expect(out.breakPlans).toEqual({});
    expect(out.progress.rhythmAck).toEqual({});
  });

  it('fills settings field by field, including nested thresholds', () => {
    const out = validateAppData(
      variant(
        set('settings', { dayStartMin: 300, anchorThreshold: { window: 21 }, upgradeThreshold: { minDaysOnLevel: 28 } }),
      ),
    );
    expect(out.settings).toEqual({
      ...defaultSettings(),
      dayStartMin: 300,
      anchorThreshold: { window: 21, minDone: 10 },
      upgradeThreshold: { window: 14, minDone: 12, minDaysOnLevel: 28 },
    });
  });

  it('treats null optional fields as absent and drops unknown keys', () => {
    const out = validateAppData(
      variant((d) => {
        set('entries.en-coffee.location', null)(d);
        set('entries.en-coffee.somethingNew', 1)(d);
        set('extra', true)(d);
        set('settings.handedness', null)(d);
      }),
    );
    expect(out.entries['en-coffee']).not.toHaveProperty('location');
    expect(out.entries['en-coffee']).not.toHaveProperty('somethingNew');
    expect(out).not.toHaveProperty('extra');
    expect(out.settings.handedness).toBe('right');
  });

  it('normalises custom days and sorts effective-dated lists by from', () => {
    const out = validateAppData(
      variant((d) => {
        set('entries.en-breakfast.schedule', { kind: 'custom', days: [5, 1, 5, 3] })(d);
        const levels = (sample as AppData).habits['hb-read']?.levels ?? [];
        set('habits.hb-read.levels', [...levels].reverse())(d);
      }),
    );
    expect(out.entries['en-breakfast']?.schedule).toEqual({ kind: 'custom', days: [1, 3, 5] });
    expect(out.habits['hb-read']?.levels.map((l) => l.from)).toEqual(['2026-09-02', '2026-09-10']);
  });

  it('keeps dangling references (the timeline shows them as orphans)', () => {
    const out = validateAppData(
      variant((d) => {
        set('habits.hb-read.anchor', { type: 'entry', id: 'gone' })(d);
        set('habits.hb-read.identityId', 'nobody')(d);
      }),
    );
    expect(out.habits['hb-read']?.anchor).toEqual({ type: 'entry', id: 'gone' });
  });

  it('accepts an empty document from the onboarding start', () => {
    const empty = {
      schemaVersion: 1,
      rev: 0,
      createdAt: '2026-10-22T00:00:00.000Z',
      updatedAt: '2026-10-22T00:00:00.000Z',
      settings: defaultSettings(),
      identities: {},
      entries: {},
      habits: {},
      checkIns: {},
      breakPlans: {},
      progress: defaultProgress(),
    };
    expect(validateAppData(empty)).toEqual(empty);
  });

  it('throws SCHEMA_NEWER for a newer document', () => {
    expect(failure(variant(set('schemaVersion', SCHEMA_VERSION + 1)))).toEqual({ code: 'SCHEMA_NEWER', detail: 2 });
  });

  const wrongShapes: [string, unknown, string][] = [
    ['not an object', null, '$'],
    ['an array', [], '$'],
    ['no schemaVersion', variant(remove('schemaVersion')), 'schemaVersion'],
    ['old schemaVersion', variant(set('schemaVersion', 0)), 'schemaVersion'],
    ['negative rev', variant(set('rev', -1)), 'rev'],
    ['fractional rev', variant(set('rev', 1.5)), 'rev'],
    ['bad createdAt', variant(set('createdAt', 'yesterday')), 'createdAt'],
    ['unknown theme', variant(set('settings.theme', 'blue')), 'settings.theme'],
    ['dayStartMin out of range', variant(set('settings.dayStartMin', 1440)), 'settings.dayStartMin'],
    ['threshold not a number', variant(set('settings.anchorThreshold.window', '14')), 'settings.anchorThreshold.window'],
    ['statement not a string', variant(set('identities.id-read.statement', 5)), 'identities.id-read.statement'],
    ['id differs from key', variant(set('identities.id-read.id', 'other')), 'identities.id-read.id'],
    ['entry time out of range', variant(set('entries.en-coffee.timeMin', 1500)), 'entries.en-coffee.timeMin'],
    ['entry rating unknown', variant(set('entries.en-coffee.rating', '++')), 'entries.en-coffee.rating'],
    ['entry rating missing', variant(remove('entries.en-coffee.rating')), 'entries.en-coffee.rating'],
    ['entry kind unknown', variant(set('entries.en-coffee.kind', 'habit')), 'entries.en-coffee.kind'],
    ['empty custom days', variant(set('entries.en-breakfast.schedule.days', [])), 'entries.en-breakfast.schedule.days'],
    ['weekday 7', variant(set('entries.en-breakfast.schedule.days', [7])), 'entries.en-breakfast.schedule.days[0]'],
    ['two wake bookends', variant(set('entries.en-home.role', 'wake')), 'entries.en-home.role'],
    ['entries missing', variant(remove('entries')), 'entries'],
    ['no levels', variant(set('habits.hb-read.levels', [])), 'habits.hb-read.levels'],
    ['bad level date', variant(set('habits.hb-read.levels.0.from', '2026-13-01')), 'habits.hb-read.levels[0].from'],
    ['bad schedule value', variant(set('habits.hb-read.schedules.1.value', { kind: 'often' })), 'habits.hb-read.schedules[1].value.kind'],
    ['anchor type unknown', variant(set('habits.hb-read.anchor.type', 'identity')), 'habits.hb-read.anchor.type'],
    ['laws.attractive kind', variant(set('habits.hb-read.laws.attractive.kind', 'gift')), 'habits.hb-read.laws.attractive.kind'],
    ['laws.easy without prep', variant(remove('habits.hb-read.laws.easy.prep')), 'habits.hb-read.laws.easy.prep'],
    ['task lever unknown', variant(set('habits.hb-read.tasks.0.lever', 'fun')), 'habits.hb-read.tasks[0].lever'],
    ['lifecycle unknown', variant(set('habits.hb-read.lifecycle', 'done')), 'habits.hb-read.lifecycle'],
    ['pause end not a date', variant(set('habits.hb-read.pauses.0.to', 'soon')), 'habits.hb-read.pauses[0].to'],
    ['tasks missing', variant(remove('habits.hb-read.tasks')), 'habits.hb-read.tasks'],
    ['check-in key mismatch', variant(set('checkIns.hb-read|2026-10-17.date', '2026-10-16')), 'checkIns.hb-read|2026-10-17'],
    ['done without size', variant(remove('checkIns.hb-read|2026-10-17.size')), 'checkIns.hb-read|2026-10-17.size'],
    ['skip reason unknown', variant(set('checkIns.hb-read|2026-10-19.reason', 'lazy')), 'checkIns.hb-read|2026-10-19.reason'],
    ['status unknown', variant(set('checkIns.hb-read|2026-10-20.status', 'unconfirmed')), 'checkIns.hb-read|2026-10-20.status'],
    ['tzOffsetMin missing', variant(remove('checkIns.hb-read|2026-10-20.tzOffsetMin')), 'checkIns.hb-read|2026-10-20.tzOffsetMin'],
    ['breakPlans not an object', variant(set('breakPlans', [])), 'breakPlans'],
    ['break plan without cue', variant(set('breakPlans', { b1: { id: 'b1', entryId: 'en-home' } })), 'breakPlans.b1.cue'],
    ['progress missing', variant(remove('progress')), 'progress'],
    ['onboarding step unknown', variant(set('progress.onboardingStep', 'later')), 'progress.onboardingStep'],
    ['rhythmAck value', variant(set('progress.rhythmAck.hb-read', 'today')), 'progress.rhythmAck.hb-read'],
  ];
  it.each(wrongShapes)('rejects %s with INVALID_INPUT at its path', (_name, raw, path) => {
    expect(failure(raw)).toEqual({ code: 'INVALID_INPUT', detail: path });
  });

  it('validates a complete break plan when one is present', () => {
    const plan = {
      id: 'b1',
      entryId: 'en-home',
      statement: { kind: 'iAmNot', text: 'để điện thoại ngoài phòng ngủ' },
      cue: { precedingEntryId: 'en-coffee', feelings: ['Mệt'] },
      need: 'stress',
      invisible: [],
      difficult: [{ id: 't9', text: 'Đăng xuất app', lever: 'easy', createdAt: '2026-10-01T00:00:00.000Z' }],
      unattractive: { reframe: 'Không cần lướt' },
      events: [{ date: '2026-10-02', at: '2026-10-02T12:00:00.000Z', type: 'avoided' }],
      status: 'active',
      createdAt: '2026-10-01T00:00:00.000Z',
      updatedAt: '2026-10-01T00:00:00.000Z',
    };
    expect(validateAppData(variant(set('breakPlans', { b1: plan }))).breakPlans.b1).toEqual(plan);
  });
});

describe('backups', () => {
  const data = validateAppData(sample);

  it('round-trips through makeBackup, JSON and parseBackup', () => {
    const text = JSON.stringify(makeBackup(data, '2026-10-22T01:00:00.000Z', '0.1.0'));
    expect(parseBackup(text)).toEqual({ ok: true, data, exportedAt: '2026-10-22T01:00:00.000Z' });
  });

  it('wraps the data with the nep-backup envelope', () => {
    expect(makeBackup(data, '2026-10-22T01:00:00.000Z', '0.1.0')).toEqual({
      kind: 'nep-backup',
      format: 1,
      appVersion: '0.1.0',
      exportedAt: '2026-10-22T01:00:00.000Z',
      data,
    });
  });

  const envelope = (over: Json) =>
    JSON.stringify({ kind: 'nep-backup', format: 1, appVersion: '0.1.0', exportedAt: '2026-10-22T01:00:00.000Z', data, ...over });

  it.each([
    ['not JSON', '{oops'],
    ['an array', '[]'],
    ['another app', envelope({ kind: 'atomic-backup' })],
    ['raw data without the envelope', JSON.stringify(data)],
    ['no exportedAt', envelope({ exportedAt: undefined })],
    ['malformed data', envelope({ data: { ...data, habits: 3 } })],
    ['no data', envelope({ data: undefined })],
  ])('reports %s as invalid', (_name, text) => {
    expect(parseBackup(text)).toEqual({ ok: false, reason: 'invalid' });
  });

  it.each([
    ['a newer backup format', envelope({ format: 2 })],
    ['a newer schema', envelope({ data: { ...data, schemaVersion: SCHEMA_VERSION + 1 } })],
  ])('reports %s as newer', (_name, text) => {
    expect(parseBackup(text)).toEqual({ ok: false, reason: 'newer' });
  });

  it('summarises active entries, live habits and done check-ins for the preview', () => {
    expect(backupSummary(data)).toEqual({ entries: 5, habits: 2, done: 3 });
  });
});
