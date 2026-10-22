import { describe, expect, it } from 'vitest';
import { DomainError } from './errors';
import { MIGRATIONS, migrate, schemaVersionOf } from './migrations';
import { SCHEMA_VERSION } from './types';
import { validateAppData } from './validation';

const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });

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
});

describe('migrate', () => {
  it('has one step per version bump', () => {
    expect(MIGRATIONS).toHaveLength(SCHEMA_VERSION - 1);
  });

  it('returns a validated copy of a current document', () => {
    const raw = fixtures['./__fixtures__/v1.sample.json'];
    const out = migrate(raw);
    expect(out).toEqual(raw);
    expect(out).not.toBe(raw);
  });

  it('throws SCHEMA_NEWER for a newer document', () => {
    expect(codeOf(() => migrate({ schemaVersion: SCHEMA_VERSION + 1 }))).toBe('SCHEMA_NEWER');
  });

  it('throws INVALID_INPUT for anything without a usable version or with a bad shape', () => {
    for (const raw of [null, 'text', [], {}, { schemaVersion: '1' }, { schemaVersion: 0 }, { schemaVersion: 1.5 }]) {
      expect(codeOf(() => migrate(raw))).toBe('INVALID_INPUT');
    }
    expect(codeOf(() => migrate({ schemaVersion: 1, rev: 0 }))).toBe('INVALID_INPUT');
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
