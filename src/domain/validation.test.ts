import { describe, expect, it } from 'vitest';
import { DomainError } from './errors';
import { BASELINE_RUN_ID, migrate } from './migrations';
import { reflectHistory, reviewNote } from './review';
import { makeDemoData } from './seed';
import { MAX_TEXT } from './textLimit';
import { addDays } from './time';
import { SCHEMA_VERSION, type AppData, type BreakPlan, type ISODateTime } from './types';
import {
  backupSummary,
  defaultProgress,
  defaultSettings,
  IMPORT_LIMITS,
  makeBackup,
  MAX_BACKUP_CHARS,
  MAX_REV,
  parseBackup,
  repairPlans,
  REV_RESTART,
  validateAppData,
} from './validation';

const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });
/** The current-schema sample: validateAppData expects a migrated document. */
const sample = fixtures['./__fixtures__/v3.sample.json'];

type Json = Record<string, unknown>;

/** A deep copy of the v3 sample with `edit` applied. */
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

/** A copy of the sample habit hb-read under another id. */
const habitCopy = (id: string): Json => ({ ...(structuredClone((sample as AppData).habits['hb-read']) as unknown as Json), id });

/** `d` with an entry stored under the key '__proto__'. Built through JSON text: in an object literal or
 *  by assignment, __proto__ sets the prototype instead of adding a key. */
function protoKeyed(d: Json): Json {
  const entry = { ...(sample as AppData).entries['en-coffee'], id: '__proto__' };
  return JSON.parse(JSON.stringify(d).replace('"entries":{', `"entries":{"__proto__":${JSON.stringify(entry)},`)) as Json;
}

/** The sample with `key` filled up to `n` records, copies of `templateId` under fresh ids. */
function filled(key: 'habits' | 'entries' | 'identities' | 'breakPlans', templateId: string, n: number): Json {
  return variant((d) => {
    const rec = d[key] as Record<string, Json>;
    const template = rec[templateId];
    for (let i = 0; Object.keys(rec).length < n; i++) rec[`x${i}`] = { ...structuredClone(template), id: `x${i}` };
  });
}

/** The value at a dotted path, or undefined when the path no longer leads anywhere. */
function valueAt(root: unknown, path: string): unknown {
  let cur = root;
  for (const p of path.split('.')) cur = typeof cur === 'object' && cur !== null ? (cur as Json)[p] : undefined;
  return cur;
}

/** The dotted path of every string value in `v` (not keys). */
function stringPaths(v: unknown, path = ''): string[] {
  if (typeof v === 'string') return [path];
  const child = (k: string | number) => (path ? `${path}.${k}` : String(k));
  if (Array.isArray(v)) return v.flatMap((x, i) => stringPaths(x, child(i)));
  if (typeof v === 'object' && v !== null) return Object.entries(v).flatMap(([k, x]) => stringPaths(x, child(k)));
  return [];
}

/** Where a current-schema document holds text a person typed, by position, written from types.ts. */
const TEXT_SLOTS = [
  /^identities\.[^.]+\.(statement|desiredOutcome)$/,
  /^entries\.[^.]+\.(label|location|ratingNote)$/,
  /^habits\.[^.]+\.(behavior|location|(levels|tasks)\.\d+\.text|laws\.(motive|obvious\.cue|attractive\.(wanted|text)|easy\.prep|satisfying\.reward))$/,
  /^breakPlans\.[^.]+\.(statement\.text|cue\.people|needNote|(invisible|difficult)\.\d+\.text|unattractive\.(reframe|pointAndCall)|unsatisfying\.(partner|consequence)|events\.\d+\.cueNote)$/,
  /^weeklyReviews\.[^.]+\.(helped|hard|next)$/,
  /^scorecardRuns\.[^.]+\.entries\.\d+\.label$/,
];
const isTextPath = (path: string) => TEXT_SLOTS.some((re) => re.test(path));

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
  it('accepts the v3 sample unchanged, as a fresh copy', () => {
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

  it('keeps a known entry icon and drops one it does not know or one on a bookend', () => {
    const out = validateAppData(
      variant((d) => {
        set('entries.en-coffee.icon', 'tea')(d);
        set('entries.en-tv.icon', 'dot')(d);
        set('entries.en-phone.icon', 'rocket')(d);
        set('entries.en-home.icon', 7)(d);
        set('entries.en-wake.icon', 'alarm')(d);
        // A hand-edited file may say null for "not a bookend".
        set('entries.en-old.role', null)(d);
        set('entries.en-old.icon', 'book')(d);
        set('habits.hb-read.icon', 'book')(d);
      }),
    );
    expect(out.habits['hb-read']?.icon).toBe('book');
    expect(validateAppData(variant(set('habits.hb-read.icon', 'rocket'))).habits['hb-read']).not.toHaveProperty('icon');
    expect(out.entries['en-old']?.icon).toBe('book');
    expect(out.entries['en-coffee']?.icon).toBe('tea');
    expect(out.entries['en-tv']?.icon).toBe('dot');
    expect(out.entries['en-phone']).not.toHaveProperty('icon');
    expect(out.entries['en-home']).not.toHaveProperty('icon');
    expect(out.entries['en-wake']).not.toHaveProperty('icon');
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
      schemaVersion: SCHEMA_VERSION,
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
      weeklyReviews: {},
      scorecardRuns: {},
    };
    expect(validateAppData(empty)).toEqual(empty);
  });

  it('restarts a rev above MAX_REV at REV_RESTART and keeps one at or below it', () => {
    for (const rev of [MAX_REV + 1, MAX_REV + 2, Number.MAX_SAFE_INTEGER, 2 ** 53, 2 ** 53 + 2, 1e308]) {
      expect(validateAppData(variant(set('rev', rev))).rev, String(rev)).toBe(REV_RESTART);
    }
    for (const rev of [0, 5, REV_RESTART, REV_RESTART + 1, MAX_REV - 1, MAX_REV]) {
      expect(validateAppData(variant(set('rev', rev))).rev, String(rev)).toBe(rev);
    }
    expect(REV_RESTART).toBe(2 ** 50);
    expect(MAX_REV).toBe(2 ** 52);
  });

  it('heals a frozen rev on its next load: every later save reloads as saved, above what an open tab holds', () => {
    // An older build stored a crafted import's rev, 2^53, where rev + 1 === rev.
    let stored = JSON.stringify(variant(set('rev', 2 ** 53)));
    let tabA = validateAppData(JSON.parse(stored));
    const tabB = validateAppData(JSON.parse(stored));
    for (let save = 1; save <= 3; save++) {
      tabA = { ...tabA, rev: tabA.rev + 1 };
      stored = JSON.stringify(tabA);
      const reread = validateAppData(JSON.parse(stored)).rev;
      expect(reread).toBe(REV_RESTART + save);
      // Tab B adopts a stored rev strictly above its own.
      expect(reread).toBeGreaterThan(tabB.rev);
    }
    // Round one pinned it at the cap instead: the first save already reloaded no higher than tab B.
    const oldRev = (rev: number) => Math.min(rev, MAX_REV);
    expect(oldRev(oldRev(2 ** 53) + 1)).toBe(oldRev(2 ** 53));
  });

  it('throws SCHEMA_NEWER for a newer document', () => {
    expect(failure(variant(set('schemaVersion', SCHEMA_VERSION + 1)))).toEqual({ code: 'SCHEMA_NEWER', detail: 4 });
  });

  const wrongShapes: [string, unknown, string][] = [
    ['not an object', null, '$'],
    ['an array', [], '$'],
    ['no schemaVersion', variant(remove('schemaVersion')), 'schemaVersion'],
    ['old schemaVersion', variant(set('schemaVersion', 0)), 'schemaVersion'],
    ['a v1 document that was not migrated', variant(set('schemaVersion', 1)), 'schemaVersion'],
    ['a v2 document that was not migrated', variant(set('schemaVersion', 2)), 'schemaVersion'],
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
    // Names every plain object answers to: data.habits['constructor'] would find a function.
    ['an anchor id Object.prototype has', variant(set('habits.hb-read.anchor', { type: 'habit', id: 'constructor' })), 'habits.hb-read.anchor.id'],
    ['an identityId Object.prototype has', variant(set('habits.hb-read.identityId', 'hasOwnProperty')), 'habits.hb-read.identityId'],
    ['a plan entryId Object.prototype has', variant(set('breakPlans.bp-phone.entryId', 'toString')), 'breakPlans.bp-phone.entryId'],
    ['a plan cue Object.prototype has', variant(set('breakPlans.bp-phone.cue.precedingEntryId', 'valueOf')), 'breakPlans.bp-phone.cue.precedingEntryId'],
    ['a record key Object.prototype has', variant(set('habits.constructor', habitCopy('constructor'))), 'habits.constructor'],
    ['a __proto__ record key', protoKeyed(variant()), 'entries.__proto__'],
  ];
  it.each(wrongShapes)('rejects %s with INVALID_INPUT at its path', (_name, raw, path) => {
    expect(failure(raw)).toEqual({ code: 'INVALID_INPUT', detail: path });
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

  it('migrates a v1.1 backup (schema 2), building its baseline run from the file', () => {
    const v2 = fixtures['./__fixtures__/v2.sample.json'] as Json;
    const parsed = parseBackup(envelope({ appVersion: '1.1.0', data: v2 }));
    if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
    expect(parsed.data.schemaVersion).toBe(SCHEMA_VERSION);
    expect(parsed.data.weeklyReviews).toEqual({});
    expect(Object.values(parsed.data.scorecardRuns).map((r) => ({ id: r.id, kind: r.kind, at: r.at }))).toEqual([
      { id: BASELINE_RUN_ID, kind: 'baseline', at: v2.updatedAt },
    ]);
    // The baseline is only the "before" of the next re-run, never a history row.
    expect(reflectHistory(parsed.data)).toEqual([]);
  });

  it('summarises active entries, live habits and done check-ins for the preview', () => {
    expect(backupSummary(data)).toEqual({ entries: 7, habits: 2, done: 3 });
  });

  it('gives back data that reads back the same after a reload (JSON, then validateAppData)', () => {
    const v2 = fixtures['./__fixtures__/v2.sample.json'] as Json;
    for (const file of [envelope({}), envelope({ appVersion: '1.1.0', data: v2 })]) {
      const parsed = parseBackup(file);
      if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
      expect(validateAppData(JSON.parse(JSON.stringify(parsed.data)))).toEqual(parsed.data);
    }
  });

  it('refuses ids that Object.prototype answers to, as keys and as references', () => {
    const files = [
      envelope({ data: variant(set('habits.hb-run.anchor', { type: 'habit', id: 'constructor' })) }),
      envelope({ data: variant(set('habits.hb-read.identityId', '__proto__')) }),
      envelope({ data: variant(set('breakPlans.bp-phone.entryId', 'toString')) }),
      envelope({ data: variant(set('breakPlans.bp-phone.replacementHabitId', 'hasOwnProperty')) }),
      envelope({ data: variant(set('breakPlans.bp-phone.cue.precedingEntryId', 'valueOf')) }),
      envelope({ data: variant(set('habits.constructor', habitCopy('constructor'))) }),
      envelope({ data: protoKeyed(variant()) }),
    ];
    expect(files.map(parseBackup)).toEqual(files.map(() => ({ ok: false, reason: 'invalid' })));
    // An ordinary unknown id is still only a dangling reference.
    expect(parseBackup(envelope({ data: variant(set('habits.hb-run.anchor', { type: 'habit', id: 'nope' })) })).ok).toBe(true);
  });

  it('restarts an imported rev above MAX_REV at REV_RESTART and keeps one at or below it', () => {
    const revOf = (rev: number) => {
      const parsed = parseBackup(envelope({ data: variant(set('rev', rev)) }));
      return parsed.ok ? parsed.data.rev : parsed.reason;
    };
    expect([2 ** 53, 1e308, MAX_REV + 1].map(revOf)).toEqual([REV_RESTART, REV_RESTART, REV_RESTART]);
    expect([MAX_REV, 7].map(revOf)).toEqual([MAX_REV, 7]);
  });

  describe('import limits', () => {
    const counts: ['habits' | 'entries' | 'identities' | 'breakPlans', string][] = [
      ['habits', 'hb-read'],
      ['entries', 'en-coffee'],
      ['identities', 'id-read'],
      // Ended plans count too.
      ['breakPlans', 'bp-tv'],
    ];
    it.each(counts)('accepts %s at the limit and refuses one more', (key, template) => {
      expect(parseBackup(envelope({ data: filled(key, template, IMPORT_LIMITS[key]) })).ok).toBe(true);
      expect(parseBackup(envelope({ data: filled(key, template, IMPORT_LIMITS[key] + 1) }))).toEqual({ ok: false, reason: 'invalid' });
    });

    it('cuts free text to MAX_TEXT code points and refuses an id or key that long', () => {
      expect(IMPORT_LIMITS.textChars).toBe(MAX_TEXT);
      expect(IMPORT_LIMITS.idChars).toBe(MAX_TEXT);
      const long = 'a'.repeat(MAX_TEXT + 1);
      const cut = parseBackup(envelope({ data: variant(set('entries.en-coffee.label', long)) }));
      expect(cut.ok && cut.data.entries['en-coffee']?.label).toBe('a'.repeat(MAX_TEXT));
      const atLimit = 'a'.repeat(MAX_TEXT);
      expect(parseBackup(envelope({ data: variant(set('entries.en-coffee.label', atLimit)) }))).toMatchObject({ ok: true });

      const longKey = variant((d) => {
        (d.identities as Json)[long] = { ...(structuredClone((sample as AppData).identities['id-read']) as unknown as Json), id: long };
      });
      const longAck = variant(set(`progress.rhythmAck.${long}`, '2026-10-21'));
      for (const doc of [longKey, longAck, variant(set('habits.hb-read.anchor.id', long)), variant(set('habits.hb-read.identityId', long))]) {
        expect(parseBackup(envelope({ data: doc }))).toEqual({ ok: false, reason: 'invalid' });
      }
    });

    it("restores the app's own backup with a 50,000-character note, cut to 20,000 code points", () => {
      // The app stored it (validateAppData takes any length at launch) and exported it.
      const own = validateAppData(variant(set('entries.en-coffee.ratingNote', 'n'.repeat(50_000))));
      const parsed = parseBackup(JSON.stringify(makeBackup(own, '2026-10-30T01:00:00.000Z', '1.2.0')));
      if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
      const note = parsed.data.entries['en-coffee']?.ratingNote ?? '';
      expect(note).toBe('n'.repeat(MAX_TEXT));
      // Everything else comes back as it was.
      expect(parsed.data).toEqual({ ...own, entries: { ...own.entries, 'en-coffee': { ...own.entries['en-coffee'], ratingNote: note } } });
      // The cut document's own backup restores unchanged.
      expect(parseBackup(JSON.stringify(makeBackup(parsed.data, '2026-10-30T02:00:00.000Z', '1.2.0')))).toMatchObject({ ok: true, data: parsed.data });
    });

    it('counts a note in code points, so 20,000 emoji stay whole and a longer one is never cut inside a pair', () => {
      const noteOf = (note: string) => {
        const parsed = parseBackup(envelope({ data: variant(set('entries.en-coffee.ratingNote', note)) }));
        if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
        return parsed.data.entries['en-coffee']?.ratingNote ?? '';
      };
      const emoji = '😀'.repeat(MAX_TEXT);
      expect(noteOf(emoji)).toBe(emoji);
      const cut = noteOf(`a${emoji}`);
      expect(cut).toBe(`a${'😀'.repeat(MAX_TEXT - 1)}`);
      expect(Array.from(cut)).toHaveLength(MAX_TEXT);
      expect(/[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/.test(cut)).toBe(false);
    });

    it('cuts every free-text field of the sample and refuses every other string made that long', () => {
      // Parses as a date, so a timestamp field passes validation and only the length can refuse it.
      const long = `Oct 22 2026 (${'x'.repeat(MAX_TEXT)})`;
      expect(Number.isNaN(Date.parse(long))).toBe(false);
      const paths = stringPaths(variant());
      let cut = 0;
      let refused = 0;
      for (const path of paths) {
        const parsed = parseBackup(envelope({ data: variant(set(path, long)) }));
        if (!isTextPath(path)) {
          // Refused, or dropped by a repair (a plan's unknown cue entry, identity or replacement): never stored.
          if (!parsed.ok) refused++;
          else expect(valueAt(parsed.data, path), path).toBeUndefined();
          continue;
        }
        if (!parsed.ok) throw new Error(`${path} rejected: ${parsed.reason}`);
        // Weekly review notes keep their own 200-character cap.
        expect(valueAt(parsed.data, path), path).toBe(path.startsWith('weeklyReviews.') ? reviewNote(long) : long.slice(0, MAX_TEXT));
        cut++;
      }
      expect(cut).toBeGreaterThan(60);
      expect(refused).toBeGreaterThan(100);
    });

    const HABIT_LISTS = ['levels', 'schedules', 'pauses', 'tasks'] as const;
    /** Entry n of a habit list, valid on its own: a distinct date for a dated list, a distinct id for a task. */
    const listItem = (list: (typeof HABIT_LISTS)[number], n: number): Json => {
      const from = addDays('2000-01-01', 2 * n);
      if (list === 'levels') return { from, text: 'Đọc 1 trang', reason: 'shrink' };
      if (list === 'schedules') return { from, value: { kind: 'daily' } };
      if (list === 'pauses') return { from, to: addDays(from, 1) };
      return { id: `tk-${n}`, text: 'Mua sách', lever: 'easy', createdAt: '2026-10-01T00:00:00.000Z' };
    };
    const withList = (habitId: string, list: (typeof HABIT_LISTS)[number], n: number) =>
      set(`habits.${habitId}.${list}`, Array.from({ length: n }, (_, i) => listItem(list, i)));

    it.each(HABIT_LISTS)("accepts 1,000 of a habit's %s and refuses 1,001", (list) => {
      expect(IMPORT_LIMITS.habitList).toBe(1000);
      expect(parseBackup(envelope({ data: variant(withList('hb-read', list, 1000)) })).ok).toBe(true);
      expect(parseBackup(envelope({ data: variant(withList('hb-read', list, 1001)) }))).toEqual({ ok: false, reason: 'invalid' });
    });

    it('refuses more than 50,000 habit list items across the document', () => {
      expect(IMPORT_LIMITS.habitListsTotal).toBe(50_000);
      /** The sample plus habits with one level, one schedule and up to 1,000 pauses each, bringing the
       *  four lists to exactly `total` across the document. */
      const upTo = (total: number) =>
        variant((d) => {
          const habits = d.habits as Record<string, Json>;
          const listed = Object.values(habits).reduce((n, h) => n + HABIT_LISTS.reduce((m, l) => m + (h[l] as unknown[]).length, 0), 0);
          const copies = Math.ceil((total - listed) / 1002);
          let pauses = total - listed - 2 * copies;
          for (let i = 0; i < copies; i++) {
            const id = `hx${i}`;
            const n = Math.min(1000, pauses);
            pauses -= n;
            habits[id] = {
              ...habitCopy(id),
              levels: [listItem('levels', 0)],
              schedules: [listItem('schedules', 0)],
              tasks: [],
              laws: {},
              pauses: Array.from({ length: n }, (_, j) => listItem('pauses', j)),
            };
          }
        });
      expect(parseBackup(envelope({ data: upTo(50_000) })).ok).toBe(true);
      expect(parseBackup(envelope({ data: upTo(50_001) }))).toEqual({ ok: false, reason: 'invalid' });
    });

    it('refuses a habit with 100,000 pauses quickly, and cuts a 20-million-character label quickly', () => {
      const pauses = variant(withList('hb-read', 'pauses', 100_000));
      let started = performance.now();
      expect(parseBackup(envelope({ data: pauses }))).toEqual({ ok: false, reason: 'invalid' });
      expect(performance.now() - started).toBeLessThan(2000);

      const label = variant(set('entries.en-coffee.label', 'đ'.repeat(20_000_000)));
      const text = envelope({ data: label });
      started = performance.now();
      const parsed = parseBackup(text);
      expect(performance.now() - started).toBeLessThan(2000);
      expect(parsed.ok && parsed.data.entries['en-coffee']?.label).toBe('đ'.repeat(MAX_TEXT));
    });

    it('refuses a text longer than MAX_BACKUP_CHARS before parsing it', () => {
      expect(IMPORT_LIMITS.backupChars).toBe(MAX_BACKUP_CHARS);
      // Trailing whitespace keeps the JSON valid, so only the length can refuse it.
      const padded = envelope({}) + ' '.repeat(MAX_BACKUP_CHARS);
      expect(parseBackup(padded)).toEqual({ ok: false, reason: 'invalid' });
      expect(parseBackup(`${envelope({})}   `).ok).toBe(true);
    });

    it('accepts a heavy but real document: a plan with 7,300 events and a 10,000-character note', () => {
      // A year of the most a plan logs: AVOID_DAILY_CAP (20) avoidances a day.
      const events = Array.from({ length: 365 * 20 }, (_, i) => {
        const date = addDays('2025-10-01', Math.floor(i / 20));
        return { date, at: `${date}T02:${String(i % 20).padStart(2, '0')}:00.000Z`, type: 'avoided' };
      });
      const heavy = variant((d) => {
        set('breakPlans.bp-phone.events', events)(d);
        set('entries.en-coffee.ratingNote', 'n'.repeat(10_000))(d);
      });
      const parsed = parseBackup(envelope({ data: heavy }));
      if (!parsed.ok) throw new Error(`rejected: ${parsed.reason}`);
      expect(parsed.data.breakPlans['bp-phone']?.events).toHaveLength(7300);
      expect(parsed.data.entries['en-coffee']?.ratingNote).toHaveLength(10_000);
    });

    it('never applies to validateAppData, so a stored document over them still loads as it is', () => {
      const long = 'a'.repeat(IMPORT_LIMITS.textChars + 1);
      expect(Object.keys(validateAppData(filled('habits', 'hb-read', IMPORT_LIMITS.habits + 1)).habits)).toHaveLength(1001);
      expect(validateAppData(variant(set('entries.en-coffee.label', long))).entries['en-coffee']?.label).toBe(long);
      expect(validateAppData(variant(withList('hb-read', 'pauses', IMPORT_LIMITS.habitList + 1))).habits['hb-read']?.pauses).toHaveLength(1001);
      expect(validateAppData(variant(set('habits.hb-read.anchor.id', long))).habits['hb-read']?.anchor.id).toBe(long);
    });
  });
});

// ---------- break plans (SPEC §13.3) ----------

const samplePlans = (sample as AppData).breakPlans;
const PHONE = 'bp-phone'; // active, with events, a review, a done and a pending task
const TV = 'bp-tv'; // ended

/** The validated plans of a variant. */
const plansOf = (raw: unknown) => validateAppData(raw).breakPlans;

describe('break plans', () => {
  it('round-trips the sample plans unchanged', () => {
    expect(plansOf(sample)).toEqual(samplePlans);
    const once = validateAppData(sample);
    expect(validateAppData(JSON.parse(JSON.stringify(once)))).toEqual(once);
  });

  it('keeps a review time when present and accepts a review without one', () => {
    expect(plansOf(sample)[PHONE]?.reviews[0]).toEqual({ on: '2026-10-14', at: '2026-10-14T00:30:00.000Z', helped: 'hide', cue: 'less' });
    const untimed = plansOf(variant(remove(`breakPlans.${PHONE}.reviews.0.at`)))[PHONE];
    expect(untimed?.reviews[0]).toEqual({ on: '2026-10-14', helped: 'hide', cue: 'less' });
  });

  const planShapes: [string, (d: Json) => void, string][] = [
    ['an unknown feeling', set(`breakPlans.${PHONE}.cue.feelings`, ['tired', 'Mệt']), `breakPlans.${PHONE}.cue.feelings[1]`],
    ['an unknown need', set(`breakPlans.${PHONE}.need`, 'sleep'), `breakPlans.${PHONE}.need`],
    ['status paused', set(`breakPlans.${PHONE}.status`, 'paused'), `breakPlans.${PHONE}.status`],
    ['no startDate', remove(`breakPlans.${PHONE}.startDate`), `breakPlans.${PHONE}.startDate`],
    ['a slipCheckAckOn that is not a date', set(`breakPlans.${PHONE}.slipCheckAckOn`, '2026-10-10T00:00'), `breakPlans.${PHONE}.slipCheckAckOn`],
    ['an event type', set(`breakPlans.${PHONE}.events.0.type`, 'relapse'), `breakPlans.${PHONE}.events[0].type`],
    ['an event without at', remove(`breakPlans.${PHONE}.events.0.at`), `breakPlans.${PHONE}.events[0].at`],
    ['a review lever', set(`breakPlans.${PHONE}.reviews.0.helped`, 'obvious'), `breakPlans.${PHONE}.reviews[0].helped`],
    ['a review cue answer', set(`breakPlans.${PHONE}.reviews.0.cue`, 'more'), `breakPlans.${PHONE}.reviews[0].cue`],
    ['a review at that is not a time', set(`breakPlans.${PHONE}.reviews.0.at`, 'sáng nay'), `breakPlans.${PHONE}.reviews[0].at`],
    ['a task without createdAt', remove(`breakPlans.${PHONE}.invisible.0.createdAt`), `breakPlans.${PHONE}.invisible[0].createdAt`],
    ['a statement kind', set(`breakPlans.${PHONE}.statement.kind`, 'iWas'), `breakPlans.${PHONE}.statement.kind`],
    ['an unknown entryId', set(`breakPlans.${PHONE}.entryId`, 'gone'), `breakPlans.${PHONE}.entryId`],
    ['a key that is not the plan id', set(`breakPlans.${PHONE}.id`, 'other'), `breakPlans.${PHONE}.id`],
  ];
  it.each(planShapes)('rejects %s with INVALID_INPUT at its path', (_name, edit, path) => {
    expect(failure(variant(edit))).toEqual({ code: 'INVALID_INPUT', detail: path });
  });

  it('accepts a v1.0 task shape: the old lever key is dropped like any unknown key', () => {
    const out = plansOf(variant(set(`breakPlans.${PHONE}.difficult.0.lever`, 'easy')));
    expect(out[PHONE]?.difficult[0]).toEqual(samplePlans[PHONE]?.difficult[0]);
  });

  it('keeps needNote only with need other', () => {
    const kept = plansOf(sample)[TV];
    expect(kept).toMatchObject({ need: 'other', needNote: 'cho có việc trong tay' });
    const changed = plansOf(variant(set(`breakPlans.${TV}.need`, 'stress')))[TV];
    expect(changed?.need).toBe('stress');
    expect(changed).not.toHaveProperty('needNote');
    const noNeed = plansOf(variant(remove(`breakPlans.${TV}.need`)))[TV];
    expect(noNeed).not.toHaveProperty('need');
    expect(noNeed).not.toHaveProperty('needNote');
  });

  it('drops cueNote from avoided events and keeps it on slips', () => {
    const out = plansOf(variant(set(`breakPlans.${PHONE}.events.0.cueNote`, 'ghi nhầm')))[PHONE];
    expect(out?.events[0]).toEqual({ date: '2026-10-08', at: '2026-10-08T00:05:00.000Z', type: 'avoided' });
    expect(out?.events.find((e) => e.type === 'slip')?.cueNote).toBe('vừa tắt báo thức');
  });

  it('sorts events by (date, at) and reviews by on, keeping ties in stored order', () => {
    const events = [
      { date: '2026-10-09', at: '2026-10-09T00:10:00.000Z', type: 'avoided' },
      { date: '2026-10-08', at: '2026-10-08T00:20:00.000Z', type: 'avoided' },
      { date: '2026-10-08', at: '2026-10-08T00:05:00.000Z', type: 'slip', cueNote: 'a' },
      { date: '2026-10-08', at: '2026-10-08T00:05:00.000Z', type: 'avoided' },
    ];
    const reviews = [{ on: '2026-10-21' }, { on: '2026-10-14', helped: 'unsure' }];
    const out = plansOf(
      variant((d) => {
        set(`breakPlans.${PHONE}.events`, events)(d);
        set(`breakPlans.${PHONE}.reviews`, reviews)(d);
      }),
    )[PHONE];
    expect(out?.events.map((e) => `${e.at}|${e.type}`)).toEqual([
      '2026-10-08T00:05:00.000Z|slip',
      '2026-10-08T00:05:00.000Z|avoided',
      '2026-10-08T00:20:00.000Z|avoided',
      '2026-10-09T00:10:00.000Z|avoided',
    ]);
    expect(out?.reviews).toEqual([{ on: '2026-10-14', helped: 'unsure' }, { on: '2026-10-21' }]);
  });

  it('defaults reviews to [] and dedupes feelings', () => {
    const out = plansOf(
      variant((d) => {
        remove(`breakPlans.${PHONE}.reviews`)(d);
        set(`breakPlans.${PHONE}.cue.feelings`, ['tired', 'bored', 'tired'])(d);
      }),
    )[PHONE];
    expect(out?.reviews).toEqual([]);
    expect(out?.cue.feelings).toEqual(['tired', 'bored']);
  });

  it('drops entries.*.breakPlanId (the v1 reserved field)', () => {
    const out = validateAppData(variant(set('entries.en-phone.breakPlanId', PHONE)));
    expect(out.entries['en-phone']).not.toHaveProperty('breakPlanId');
    expect(out.entries['en-phone']).toEqual((sample as AppData).entries['en-phone']);
  });

  describe('repairs', () => {
    const ended = (p: BreakPlan | undefined) => ({ status: p?.status, endedAt: p?.endedAt, reviewOn: p?.reviewOn });

    it('keeps the newest of two live plans on one entry and ends the other', () => {
      const older = { ...samplePlans[PHONE], id: 'bp-old', createdAt: '2026-10-01T00:00:00.000Z', updatedAt: '2026-10-02T00:00:00.000Z' };
      const out = plansOf(variant(set('breakPlans.bp-old', older)));
      expect(out[PHONE]).toEqual(samplePlans[PHONE]);
      expect(ended(out['bp-old'])).toEqual({ status: 'ended', endedAt: '2026-10-02T00:00:00.000Z', reviewOn: undefined });
      expect(out['bp-old']).not.toHaveProperty('reviewOn');
    });

    it('breaks a createdAt tie by id, as livePlanFor does', () => {
      const twin = { ...samplePlans[PHONE], id: 'bp-zz' };
      const out = plansOf(variant(set('breakPlans.bp-zz', twin)));
      expect(out['bp-zz']?.status).toBe('active');
      expect(out[PHONE]?.status).toBe('ended');
    });

    it('ends a live plan on an archived entry', () => {
      const out = plansOf(variant(set('entries.en-phone.archivedAt', '2026-10-21T00:00:00.000Z')))[PHONE];
      expect(ended(out)).toEqual({ status: 'ended', endedAt: samplePlans[PHONE]?.updatedAt, reviewOn: undefined });
    });

    it('ends a live plan on a bookend', () => {
      const out = plansOf(variant(set(`breakPlans.${PHONE}.entryId`, 'en-sleep')))[PHONE];
      expect(ended(out)).toEqual({ status: 'ended', endedAt: samplePlans[PHONE]?.updatedAt, reviewOn: undefined });
    });

    it('fills endedAt on an ended plan and drops its reviewOn', () => {
      const out = plansOf(
        variant((d) => {
          remove(`breakPlans.${TV}.endedAt`)(d);
          set(`breakPlans.${TV}.reviewOn`, '2026-09-12')(d);
        }),
      )[TV];
      expect(ended(out)).toEqual({ status: 'ended', endedAt: samplePlans[TV]?.updatedAt, reviewOn: undefined });
      expect(out).not.toHaveProperty('reviewOn');
    });

    it('gives an active plan without reviewOn its first review at startDate + 7, and drops a stray endedAt', () => {
      const out = plansOf(
        variant((d) => {
          remove(`breakPlans.${PHONE}.reviewOn`)(d);
          set(`breakPlans.${PHONE}.endedAt`, '2026-10-09T00:00:00.000Z')(d);
        }),
      )[PHONE];
      expect(out?.reviewOn).toBe('2026-10-14');
      expect(out).not.toHaveProperty('endedAt');
    });

    it('a reviewOn derived from startDate is always a valid DateKey', () => {
      // startDate + 7 past 9999-12-31 has a five-digit year, which the next load would refuse.
      const reviewOn = (startDate: string) => {
        const out = plansOf(
          variant((d) => {
            set(`breakPlans.${PHONE}.startDate`, startDate)(d);
            remove(`breakPlans.${PHONE}.reviewOn`)(d);
          }),
        );
        expect(() => validateAppData(JSON.parse(JSON.stringify({ ...(sample as AppData), breakPlans: out })))).not.toThrow();
        return out[PHONE]?.reviewOn;
      };
      // The last start whose first review still fits keeps startDate + 7; later ones fall back to startDate.
      expect(['9999-12-24', '9999-12-25', '9999-12-31'].map(reviewOn)).toEqual(['9999-12-31', '9999-12-25', '9999-12-31']);
    });

    it('drops an unknown cue entry, identity or replacement, and keeps a retired replacement', () => {
      const out = plansOf(
        variant((d) => {
          set(`breakPlans.${PHONE}.cue.precedingEntryId`, 'gone')(d);
          set(`breakPlans.${PHONE}.identityId`, 'nobody')(d);
          set(`breakPlans.${PHONE}.replacementHabitId`, 'hb-gone')(d);
          set(`breakPlans.${TV}.replacementHabitId`, 'hb-run')(d);
        }),
      );
      expect(out[PHONE]?.cue).toEqual({ feelings: ['tired', 'bored'], people: 'một mình' });
      expect(out[PHONE]).not.toHaveProperty('identityId');
      expect(out[PHONE]).not.toHaveProperty('replacementHabitId');
      expect(out[TV]?.replacementHabitId).toBe('hb-run');
    });

    it('keeps a cue entry or identity that is archived: it is known history', () => {
      const out = plansOf(
        variant((d) => {
          set(`breakPlans.${PHONE}.cue.precedingEntryId`, 'en-old')(d);
          set(`breakPlans.${PHONE}.identityId`, 'id-old')(d);
        }),
      )[PHONE];
      expect(out?.cue.precedingEntryId).toBe('en-old');
      expect(out?.identityId).toBe('id-old');
    });

    it('is idempotent and never mutates its input', () => {
      const data = validateAppData(sample);
      const plans = deepFreeze(structuredClone(data.breakPlans));
      const before = JSON.stringify(plans);
      const once = repairPlans(data.entries, plans, data.habits, data.identities);
      expect(JSON.stringify(plans)).toBe(before);
      expect(repairPlans(data.entries, once, data.habits, data.identities)).toEqual(once);
    });
  });
});

// ---------- reflection (SPEC §14.3) ----------

const READ_17 = 'checkIns.hb-read|2026-10-17';
const READ_18 = 'checkIns.hb-read|2026-10-18';
const SKIP_19 = 'checkIns.hb-read|2026-10-19';
const WEEK = '2026-10-12';
const RUN = 'run-oct';

describe('reflection records', () => {
  it('round-trips v3 feels, reviews and runs, also through JSON', () => {
    const out = validateAppData(sample);
    expect(out.checkIns['hb-read|2026-10-18']).toMatchObject({ status: 'done', feel: 'light', feelAsked: true });
    expect(out.weeklyReviews).toEqual((sample as AppData).weeklyReviews);
    expect(out.scorecardRuns).toEqual((sample as AppData).scorecardRuns);
    expect(validateAppData(JSON.parse(JSON.stringify(out)))).toEqual(out);
  });

  it('defaults weeklyReviews and scorecardRuns to {} when absent', () => {
    const out = validateAppData(
      variant((d) => {
        remove('weeklyReviews')(d);
        remove('scorecardRuns')(d);
      }),
    );
    expect(out.weeklyReviews).toEqual({});
    expect(out.scorecardRuns).toEqual({});
  });

  it('drops a feelAsked that is not true, and feel or feelAsked on a check-in that is not done', () => {
    const out = validateAppData(
      variant((d) => {
        set(`${READ_18}.feelAsked`, 'yes')(d);
        set(`${SKIP_19}.feel`, 'heavy')(d);
        set(`${SKIP_19}.feelAsked`, true)(d);
      }),
    );
    expect(out.checkIns['hb-read|2026-10-18']).toMatchObject({ feel: 'light' });
    expect(out.checkIns['hb-read|2026-10-18']).not.toHaveProperty('feelAsked');
    expect(out.checkIns['hb-read|2026-10-19']).not.toHaveProperty('feel');
    expect(out.checkIns['hb-read|2026-10-19']).not.toHaveProperty('feelAsked');
  });

  it('reads progress.reviewDismissedWeek', () => {
    expect(validateAppData(variant(set('progress.reviewDismissedWeek', WEEK))).progress.reviewDismissedWeek).toBe(WEEK);
    expect(failure(variant(set('progress.reviewDismissedWeek', 'last week')))).toEqual({
      code: 'INVALID_INPUT',
      detail: 'progress.reviewDismissedWeek',
    });
  });

  it('reads progress.feelAskedOn as a DateKey and drops anything else', () => {
    expect(validateAppData(variant(set('progress.feelAskedOn', '2026-10-22'))).progress.feelAskedOn).toBe('2026-10-22');
    for (const bad of ['hôm nay', 20261022, true, null]) {
      expect(validateAppData(variant(set('progress.feelAskedOn', bad))).progress).not.toHaveProperty('feelAskedOn');
    }
  });

  it('trims and caps review notes and drops empty ones', () => {
    const out = validateAppData(
      variant((d) => {
        set(`weeklyReviews.${WEEK}.helped`, '  Để sách sẵn  ')(d);
        set(`weeklyReviews.${WEEK}.hard`, '   ')(d);
        set(`weeklyReviews.${WEEK}.next`, 'a'.repeat(250))(d);
      }),
    ).weeklyReviews[WEEK];
    expect(out?.helped).toBe('Để sách sẵn');
    expect(out).not.toHaveProperty('hard');
    expect(out?.next).toBe('a'.repeat(200));
  });

  it('drops a review whose week is not a Monday', () => {
    const tuesday = '2026-10-13';
    const out = validateAppData(
      variant(set(`weeklyReviews.${tuesday}`, { week: tuesday, at: '2026-10-18T14:00:00.000Z', next: 'x' })),
    );
    expect(Object.keys(out.weeklyReviews)).toEqual([WEEK]);
  });

  it('keeps the first of repeated run entry ids and drops a run left with no entries', () => {
    const out = validateAppData(
      variant((d) => {
        const entries = (d.scorecardRuns as Record<string, { entries: unknown[] }>)[RUN]?.entries ?? [];
        set(`scorecardRuns.${RUN}.entries`, [...entries, { id: 'en-coffee', label: 'Pha trà', rating: '-' }])(d);
        set('scorecardRuns.run-empty', { id: 'run-empty', kind: 'rerun', on: '2026-10-20', at: '2026-10-20T13:00:00.000Z', entries: [] })(d);
      }),
    );
    expect(out.scorecardRuns[RUN]?.entries).toEqual((sample as AppData).scorecardRuns[RUN]?.entries);
    expect(out.scorecardRuns).not.toHaveProperty('run-empty');
  });

  it('keeps run entries that name entries no longer in the day', () => {
    const first = validateAppData(sample).scorecardRuns['run-first'];
    expect(first?.entries.map((e) => e.id)).toContain('en-old');
    expect(first?.entries.find((e) => e.id === 'en-breakfast')?.rating).toBeNull();
  });

  const reflectShapes: [string, (d: Json) => void, string][] = [
    ['an unknown feel', set(`${READ_17}.feel`, 'tired'), `${READ_17}.feel`],
    ['a review key that differs from its week', set(`weeklyReviews.${WEEK}.week`, '2026-10-05'), `weeklyReviews.${WEEK}.week`],
    ['a review week that is not a date', set(`weeklyReviews.${WEEK}.week`, 'tuần trước'), `weeklyReviews.${WEEK}.week`],
    ['a review without at', remove(`weeklyReviews.${WEEK}.at`), `weeklyReviews.${WEEK}.at`],
    ['a review note that is not text', set(`weeklyReviews.${WEEK}.next`, 3), `weeklyReviews.${WEEK}.next`],
    ['a run key that is not its id', set(`scorecardRuns.${RUN}.id`, 'other'), `scorecardRuns.${RUN}.id`],
    ['a run kind', set(`scorecardRuns.${RUN}.kind`, 'weekly'), `scorecardRuns.${RUN}.kind`],
    ['a run on that is not a date', set(`scorecardRuns.${RUN}.on`, '2026-10'), `scorecardRuns.${RUN}.on`],
    ['a run at that is not a time', set(`scorecardRuns.${RUN}.at`, 'tối qua'), `scorecardRuns.${RUN}.at`],
    ['a run without entries', remove(`scorecardRuns.${RUN}.entries`), `scorecardRuns.${RUN}.entries`],
    ['a run entry rating', set(`scorecardRuns.${RUN}.entries.2.rating`, '++'), `scorecardRuns.${RUN}.entries[2].rating`],
    ['a run entry without a label', remove(`scorecardRuns.${RUN}.entries.2.label`), `scorecardRuns.${RUN}.entries[2].label`],
    ['a run entry role', set(`scorecardRuns.${RUN}.entries.0.role`, 'noon'), `scorecardRuns.${RUN}.entries[0].role`],
    ['weeklyReviews not an object', set('weeklyReviews', []), 'weeklyReviews'],
  ];
  it.each(reflectShapes)('rejects %s with INVALID_INPUT at its path', (_name, edit, path) => {
    expect(failure(variant(edit))).toEqual({ code: 'INVALID_INPUT', detail: path });
  });
});

// ---------- import limits against round one ----------

function rng(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
}

// Pairs, lone surrogates, a combining mark and spaces; a long text uses only single-unit pieces, so
// round one's UTF-16 count and the code-point cut agree on where it ends.
const SHORT_PIECES = ['a', 'é', 'Đ', ' ', '\n', '😀', '👍🏽', '\ud83d', '\ude00', '́', '.'];
const LONG_PIECES = ['a', 'é', 'Đ', 'ọ', ' ', '.', '́'];
const randomFrom = (pieces: readonly string[]) => (r: () => number, n: number) =>
  Array.from({ length: n }, () => pieces[Math.floor(r() * pieces.length)] ?? '').join('');
const randomText = randomFrom(SHORT_PIECES);
const randomLongText = randomFrom(LONG_PIECES);

describe('import limits against round one', () => {
  let n = 0;
  const demo = makeDemoData('2026-10-22', () => `demo-${++n}`, '2026-10-22T00:30:00.000Z') as unknown as Json;
  const bases = [...['v1', 'v2', 'v3'].map((v) => fixtures[`./__fixtures__/${v}.sample.json`] as Json), demo];
  const file = (data: Json) =>
    JSON.stringify({ kind: 'nep-backup', format: 1, appVersion: '1.2.0', exportedAt: '2026-10-30T01:00:00.000Z', data });
  const INVALID = { ok: false, reason: 'invalid' };

  it("gives round one's answer once long free text is cut, and refuses a habit list over its cap", () => {
    const tally = { same: 0, cut: 0, lists: 0, refused: 0 };
    for (let seed = 1; seed <= 300; seed++) {
      const r = rng(seed);
      const doc = structuredClone(bases[seed % bases.length]) as Json;
      const paths = stringPaths(doc);
      const pickFrom = (xs: string[]) => xs[Math.floor(r() * xs.length)] ?? '';
      // Short edits anywhere, which may break the document: then both must refuse it alike.
      for (let k = Math.floor(r() * 4); k > 0; k--) set(pickFrom(paths), randomText(r, Math.floor(r() * 12)))(doc);
      // The same document with its long free text cut by the reference cut, for round one to read.
      const precut = structuredClone(doc);
      let long = false;
      if (r() < 0.4) {
        const path = pickFrom(paths.filter(isTextPath));
        const text = randomLongText(r, MAX_TEXT + 1 + Math.floor(r() * 5000));
        set(path, text)(doc);
        set(path, Array.from(text).slice(0, MAX_TEXT).join(''))(precut);
        long = true;
      }
      // An over-long id, key or timestamp: refused by both, unless a repair drops it.
      if (r() < 0.2) {
        const path = pickFrom(paths.filter((p) => !isTextPath(p)));
        const stamp = `Oct 22 2026 (${'x'.repeat(MAX_TEXT)})`;
        for (const d of [doc, precut]) set(path, stamp)(d);
      }
      let listsOver = false;
      const habitIds = Object.keys(doc.habits as Json);
      if (r() < 0.25 && habitIds.length > 0) {
        const count = 1000 + Math.floor(r() * 2);
        const pauses = Array.from({ length: count }, (_, i) => ({ from: addDays('2000-01-01', 2 * i), to: addDays('2000-01-01', 2 * i + 1) }));
        const id = pickFrom(habitIds);
        for (const d of [doc, precut]) ((d.habits as Record<string, Json>)[id] ?? {}).pauses = pauses;
        listsOver = count > 1000;
      }
      const want = listsOver ? INVALID : oldParseBackup(file(precut));
      expect(parseBackup(file(doc)), `seed ${seed}`).toEqual(want);
      if (listsOver) tally.lists++;
      else if (!want.ok) tally.refused++;
      else if (long) tally.cut++;
      else tally.same++;
    }
    for (const count of Object.values(tally)) expect(count).toBeGreaterThan(20);
  });
});

// ---------- round one's import limits, which refused any string over 20,000 UTF-16 units ----------
// Kept here only, as the reference parseBackup must match wherever no free text is over MAX_TEXT and
// no habit list over its cap.

const OLD_LIMITS = { habits: 1000, entries: 2000, identities: 500, breakPlans: 1000, textChars: 20_000, backupChars: 100 * 1024 * 1024 } as const;

function oldHasLongText(v: unknown, max: number): boolean {
  if (typeof v === 'string') return v.length > max;
  if (Array.isArray(v)) return v.some((x) => oldHasLongText(x, max));
  if (typeof v === 'object' && v !== null) return Object.entries(v).some(([k, x]) => k.length > max || oldHasLongText(x, max));
  return false;
}

function oldCheckImportLimits(d: AppData): void {
  for (const key of ['habits', 'entries', 'identities', 'breakPlans'] as const) {
    if (Object.keys(d[key]).length > OLD_LIMITS[key]) throw new DomainError('INVALID_INPUT', key);
  }
  if (oldHasLongText(d, OLD_LIMITS.textChars)) throw new DomainError('INVALID_INPUT', '$');
}

function oldParseBackup(
  text: string,
): { ok: true; data: AppData; exportedAt: ISODateTime } | { ok: false; reason: 'invalid' | 'newer' } {
  if (text.length > OLD_LIMITS.backupChars) return { ok: false, reason: 'invalid' };
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return { ok: false, reason: 'invalid' };
  }
  const p = parsed as Json;
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed) || p.kind !== 'nep-backup' || typeof p.format !== 'number') {
    return { ok: false, reason: 'invalid' };
  }
  if (p.format > 1) return { ok: false, reason: 'newer' };
  if (p.format !== 1 || typeof p.appVersion !== 'string') return { ok: false, reason: 'invalid' };
  if (typeof p.exportedAt !== 'string' || Number.isNaN(Date.parse(p.exportedAt))) return { ok: false, reason: 'invalid' };
  try {
    const data = migrate(p.data);
    oldCheckImportLimits(data);
    validateAppData(JSON.parse(JSON.stringify(data)));
    return { ok: true, data, exportedAt: p.exportedAt };
  } catch (e) {
    if (e instanceof DomainError && e.code === 'SCHEMA_NEWER') return { ok: false, reason: 'newer' };
    if (e instanceof DomainError) return { ok: false, reason: 'invalid' };
    throw e;
  }
}
