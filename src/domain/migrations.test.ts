import { describe, expect, it } from 'vitest';
import { DomainError } from './errors';
import { MIGRATIONS, migrate, schemaVersionOf } from './migrations';
import { SCHEMA_VERSION } from './types';
import { validateAppData } from './validation';

const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });
const v1 = fixtures['./__fixtures__/v1.sample.json'] as Record<string, unknown>;
const v2 = fixtures['./__fixtures__/v2.sample.json'] as Record<string, unknown>;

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
    expect(SCHEMA_VERSION).toBe(2);
    expect(MIGRATIONS).toHaveLength(1);
    expect(MIGRATIONS).toHaveLength(SCHEMA_VERSION - 1);
  });

  it('returns a validated copy of a current document', () => {
    const out = migrate(v2);
    expect(out).toEqual(v2);
    expect(out).not.toBe(v2);
  });

  it('moves the v1 fixture to v2 with empty breakPlans and nothing else changed', () => {
    const out = migrate(v1);
    expect(out).toEqual({ ...v1, schemaVersion: 2, breakPlans: {} });
    expect(Object.values(out.entries).some((e) => 'breakPlanId' in e)).toBe(false);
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
    expect(codeOf(() => migrate({ ...v2, schemaVersion: 3 }))).toBe('SCHEMA_NEWER');
  });

  it('throws INVALID_INPUT for anything without a usable version or with a bad shape', () => {
    for (const raw of [null, 'text', [], {}, { schemaVersion: '1' }, { schemaVersion: 0 }, { schemaVersion: 1.5 }]) {
      expect(codeOf(() => migrate(raw))).toBe('INVALID_INPUT');
    }
    expect(codeOf(() => migrate({ schemaVersion: 1, rev: 0 }))).toBe('INVALID_INPUT');
    expect(codeOf(() => migrate({ schemaVersion: 2, rev: 0 }))).toBe('INVALID_INPUT');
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
