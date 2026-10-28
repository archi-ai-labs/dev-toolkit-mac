import { describe, expect, it } from 'vitest';
import { DomainError } from './errors';
import { BASELINE_RUN_ID, MIGRATIONS, migrate, newestCheckInOffset, schemaVersionOf } from './migrations';
import { SCHEMA_VERSION } from './types';
import { validateAppData } from './validation';

const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });
const v1 = fixtures['./__fixtures__/v1.sample.json'] as Record<string, unknown>;
const v2 = fixtures['./__fixtures__/v2.sample.json'] as Record<string, unknown>;
/** An older document's settings once validated: settings added since get their defaults. */
const withDefaults = (doc: Record<string, unknown>) => ({ skyMotion: true, sound: true, ...(doc.settings as object) });
const v3 = fixtures['./__fixtures__/v3.sample.json'] as Record<string, unknown>;

/** The v2 sample's day, non-archived entries in day order, as the baseline snapshot holds it. */
const V2_DAY = [
  { id: 'en-wake', label: 'Chuông báo thức reo', rating: '=', role: 'wake' },
  { id: 'en-phone', label: 'Lướt điện thoại trên giường', rating: '-' },
  { id: 'en-coffee', label: 'Pha cà phê', rating: '+' },
  { id: 'en-breakfast', label: 'Ăn sáng cùng gia đình', rating: null },
  { id: 'en-home', label: 'Về đến nhà', rating: '=' },
  { id: 'en-tv', label: 'Xem YouTube trên sofa', rating: '-' },
  { id: 'en-sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
];

function codeOf(f: () => unknown): string | undefined {
  try {
    f();
  } catch (e) {
    if (e instanceof DomainError) return e.code;
    throw e;
  }
  return undefined;
}

describe('fixtures', () => {
  it('has one sample per schema version, named v{N}.sample.json', () => {
    const names = Object.keys(fixtures).map((p) => p.replace('./__fixtures__/', '')).sort();
    expect(names).toEqual(Array.from({ length: SCHEMA_VERSION }, (_, i) => `v${i + 1}.sample.json`));
  });

  it.each(Object.entries(fixtures))('%s migrates to the current version and validates', (_path, raw) => {
    const out = migrate(raw);
    expect(out.schemaVersion).toBe(SCHEMA_VERSION);
    expect(validateAppData(out)).toEqual(out);
  });

  it('the v3 sample holds feels, a review with three notes, a baseline and a re-run', () => {
    const out = migrate(v3);
    const feels = Object.values(out.checkIns).filter((c) => c.status === 'done' && c.feel !== undefined);
    expect(feels).toHaveLength(2);
    expect(feels.filter((c) => c.status === 'done' && c.feelAsked)).toHaveLength(1);
    const reviews = Object.values(out.weeklyReviews);
    expect(reviews).toHaveLength(1);
    expect(reviews[0]).toMatchObject({ helped: expect.any(String), hard: expect.any(String), next: expect.any(String) });
    expect(Object.values(out.scorecardRuns).map((r) => r.kind).sort()).toEqual(['baseline', 'rerun']);
  });

  it('the v2 sample holds one active plan and one ended plan', () => {
    const plans = Object.values(migrate(v2).breakPlans);
    expect(plans.map((p) => p.status).sort()).toEqual(['active', 'ended']);
    const active = plans.find((p) => p.status === 'active');
    expect(active?.events.length).toBeGreaterThan(0);
    expect(active?.reviews.length).toBeGreaterThan(0);
  });
});

describe('migrate', () => {
  it('has one step per version bump', () => {
    expect(SCHEMA_VERSION).toBe(3);
    expect(MIGRATIONS).toHaveLength(2);
    expect(MIGRATIONS).toHaveLength(SCHEMA_VERSION - 1);
  });

  it('returns a validated copy of a current document: the v3 fixture validates unchanged', () => {
    const out = migrate(v3);
    expect(out).toEqual(v3);
    expect(out).not.toBe(v3);
  });

  it('moves the v1 fixture to v2 with empty breakPlans and nothing else changed', () => {
    const step = MIGRATIONS[0];
    if (!step) throw new Error('no migration');
    expect(step(v1)).toEqual({ ...v1, schemaVersion: 2, breakPlans: {} });
  });

  it('moves the v1 fixture to v3 through both steps', () => {
    const out = migrate(v1);
    expect(out.schemaVersion).toBe(3);
    expect(out.breakPlans).toEqual({});
    expect(out.weeklyReviews).toEqual({});
    expect(Object.values(out.entries).some((e) => 'breakPlanId' in e)).toBe(false);
    // v1 had finished onboarding, so it gets a baseline through the v2 -> v3 step.
    expect(Object.keys(out.scorecardRuns)).toEqual([BASELINE_RUN_ID]);
    expect(out).toEqual({
      ...v1,
      schemaVersion: 3,
      settings: withDefaults(v1),
      breakPlans: {},
      weeklyReviews: {},
      scorecardRuns: out.scorecardRuns,
    });
  });

  it('drops the reserved entries.*.breakPlanId and any v1 breakPlans', () => {
    const raw = structuredClone(v1) as { entries: Record<string, Record<string, unknown>>; breakPlans: unknown };
    const coffee = raw.entries['en-coffee'];
    if (!coffee) throw new Error('fixture changed');
    coffee.breakPlanId = 'bp-reserved';
    raw.breakPlans = { junk: { id: 'junk' } };
    const out = migrate(raw);
    expect(out.entries['en-coffee']).not.toHaveProperty('breakPlanId');
    expect(out.entries['en-coffee']).toEqual(migrate(v1).entries['en-coffee']);
    expect(out.breakPlans).toEqual({});
  });

  it('the v1 -> v2 step tolerates any shape and leaves rejection to the validator', () => {
    const step = MIGRATIONS[0];
    if (!step) throw new Error('no migration');
    expect(step({ schemaVersion: 1, entries: 'x' })).toEqual({ schemaVersion: 2, entries: 'x', breakPlans: {} });
    expect(step({ schemaVersion: 1, entries: { a: 3, b: { id: 'b', breakPlanId: 'p' } } })).toEqual({
      schemaVersion: 2,
      entries: { a: 3, b: { id: 'b' } },
      breakPlans: {},
    });
    expect(codeOf(() => migrate({ schemaVersion: 1, entries: 'x' }))).toBe('INVALID_INPUT');
  });

  it('never mutates the v1 input', () => {
    const raw = structuredClone(v1);
    const before = JSON.stringify(raw);
    migrate(raw);
    expect(JSON.stringify(raw)).toBe(before);
  });

  it('throws SCHEMA_NEWER for a newer document', () => {
    expect(codeOf(() => migrate({ schemaVersion: SCHEMA_VERSION + 1 }))).toBe('SCHEMA_NEWER');
    expect(codeOf(() => migrate({ ...v3, schemaVersion: 4 }))).toBe('SCHEMA_NEWER');
  });

  it('throws INVALID_INPUT for anything without a usable version or with a bad shape', () => {
    for (const raw of [null, 'text', [], {}, { schemaVersion: '1' }, { schemaVersion: 0 }, { schemaVersion: 1.5 }]) {
      expect(codeOf(() => migrate(raw))).toBe('INVALID_INPUT');
    }
    expect(codeOf(() => migrate({ schemaVersion: 1, rev: 0 }))).toBe('INVALID_INPUT');
    expect(codeOf(() => migrate({ schemaVersion: 2, rev: 0 }))).toBe('INVALID_INPUT');
  });
});

// ---------- v2 -> v3 (SPEC §14.3) ----------

type Json = Record<string, unknown>;
const step3 = (raw: unknown) => {
  const step = MIGRATIONS[1];
  if (!step) throw new Error('no migration');
  return step(raw) as Json;
};
const v2With = (edit: (d: Json & { progress: Json; checkIns: Json; entries: Json }) => void): Json => {
  const d = structuredClone(v2) as Json & { progress: Json; checkIns: Json; entries: Json };
  edit(d);
  return d;
};

describe('v2 -> v3', () => {
  it('gives a finished v2 document a baseline run of the day as last saved', () => {
    const out = migrate(v2);
    expect(out.schemaVersion).toBe(3);
    expect(out.weeklyReviews).toEqual({});
    expect(out.scorecardRuns).toEqual({
      [BASELINE_RUN_ID]: {
        id: BASELINE_RUN_ID,
        kind: 'baseline',
        // updatedAt 13:05Z is 20:05 on 21/10 at the newest check-in's offset (UTC+7).
        on: '2026-10-21',
        at: v2.updatedAt,
        entries: V2_DAY,
      },
    });
    // Nothing else changes: the rest of the document is the v2 one, lifted.
    expect(out).toEqual({ ...v2, schemaVersion: 3, settings: withDefaults(v2), weeklyReviews: {}, scorecardRuns: out.scorecardRuns });
  });

  it('dates the baseline with the offset of the newest check-in, at the logical day start', () => {
    // 21:30Z is 04:30 on 22/10 in UTC+7 (past 04:00) but still 21/10 in UTC.
    const late = v2With((d) => {
      d.updatedAt = '2026-10-21T21:30:00.000Z';
    });
    expect((step3(late).scorecardRuns as Json)[BASELINE_RUN_ID]).toMatchObject({ on: '2026-10-22' });
    // 18:30Z is 01:30 on 22/10 in UTC+7: before the day start, so still the logical 21/10.
    const night = v2With((d) => {
      d.updatedAt = '2026-10-21T18:30:00.000Z';
    });
    expect((step3(night).scorecardRuns as Json)[BASELINE_RUN_ID]).toMatchObject({ on: '2026-10-21' });
    // A later dayStartMin moves the boundary with it.
    const lateStart = v2With((d) => {
      d.updatedAt = '2026-10-21T21:30:00.000Z';
      (d.settings as Json).dayStartMin = 300;
    });
    expect((step3(lateStart).scorecardRuns as Json)[BASELINE_RUN_ID]).toMatchObject({ on: '2026-10-21' });
  });

  it('falls back to UTC with no check-ins', () => {
    const raw = v2With((d) => {
      d.checkIns = {};
      d.updatedAt = '2026-10-21T21:30:00.000Z';
    });
    expect((step3(raw).scorecardRuns as Json)[BASELINE_RUN_ID]).toMatchObject({ on: '2026-10-21' });
  });

  it('builds nothing while onboarding is not done, or when the day has only bookends', () => {
    expect(
      step3(
        v2With((d) => {
          d.progress.onboardingStep = 'rate';
        }),
      ).scorecardRuns,
    ).toEqual({});
    const bookendsOnly = v2With((d) => {
      d.entries = { 'en-wake': d.entries['en-wake'], 'en-sleep': d.entries['en-sleep'] };
    });
    expect(step3(bookendsOnly).scorecardRuns).toEqual({});
    expect(step3({ schemaVersion: 2, progress: { onboardingStep: 'done' }, entries: 'x' })).toMatchObject({ scorecardRuns: {} });
  });

  it('orders by order, then createdAt, then id, and reads only known ratings and roles', () => {
    const raw = v2With((d) => {
      d.entries = {
        b: { id: 'b', label: 'B', order: 2000, createdAt: '2026-09-02T00:00:00.000Z', rating: '+', role: 'other' },
        a: { id: 'a', label: 'A', order: 2000, createdAt: '2026-09-01T00:00:00.000Z', rating: '++' },
        z: { id: 'z', label: 'Z', order: 1000, role: 'wake', rating: '=' },
        gone: { id: 'gone', label: 'Gone', order: 1500, archivedAt: '2026-09-03T00:00:00.000Z', rating: '-' },
        bad: { id: 'bad', order: 1600 },
      };
    });
    expect((step3(raw).scorecardRuns as Json)[BASELINE_RUN_ID]).toMatchObject({
      entries: [
        { id: 'z', label: 'Z', rating: '=', role: 'wake' },
        { id: 'a', label: 'A', rating: null },
        { id: 'b', label: 'B', rating: '+' },
      ],
    });
  });

  it('never mutates the v2 input', () => {
    const raw = structuredClone(v2);
    const before = JSON.stringify(raw);
    migrate(raw);
    expect(JSON.stringify(raw)).toBe(before);
  });
});

describe('newestCheckInOffset', () => {
  it('reads the offset of the newest loggedAt and skips what it cannot read', () => {
    expect(newestCheckInOffset(v2.checkIns)).toBe(420);
    expect(
      newestCheckInOffset({
        a: { loggedAt: '2026-10-01T00:00:00.000Z', tzOffsetMin: 60 },
        b: { loggedAt: '2026-10-02T00:00:00.000Z', tzOffsetMin: -240 },
        c: { loggedAt: 'soon', tzOffsetMin: 0 },
        d: { loggedAt: '2026-10-03T00:00:00.000Z' },
      }),
    ).toBe(-240);
    expect(newestCheckInOffset({})).toBeUndefined();
    expect(newestCheckInOffset(undefined)).toBeUndefined();
  });
});

describe('schemaVersionOf', () => {
  it('reads the version without validating', () => {
    expect(schemaVersionOf({ schemaVersion: 3, junk: true })).toBe(3);
    expect(schemaVersionOf({ schemaVersion: '1' })).toBeUndefined();
    expect(schemaVersionOf({})).toBeUndefined();
    expect(schemaVersionOf(null)).toBeUndefined();
    expect(schemaVersionOf([1])).toBeUndefined();
    expect(schemaVersionOf({ schemaVersion: Number.NaN })).toBeUndefined();
  });
});
