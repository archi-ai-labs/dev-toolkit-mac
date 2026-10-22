import { DomainError } from './errors';
import { SCHEMA_VERSION, type AppData } from './types';
import { validateAppData } from './validation';

// One pure function per schema step. A shipped migration is never edited.
// Adding a step: bump SCHEMA_VERSION, append the step here, add __fixtures__/v{N}.sample.json.
export type Migration = (prev: unknown) => unknown; // vN -> vN+1

const isObj = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/** Index i migrates schemaVersion i+1 -> i+2. */
export const MIGRATIONS: readonly Migration[] = [
  // v1 -> v2 (SPEC §13.3): the reserved ScorecardEntry.breakPlanId goes away, and breakPlans starts
  // empty (v1 never wrote a plan). Tolerant of shape: the validator rejects what is malformed.
  (prev) => {
    const o = prev as Record<string, unknown>;
    const entries = isObj(o.entries)
      ? Object.fromEntries(
          Object.entries(o.entries).map(([k, e]) => {
            if (!isObj(e)) return [k, e];
            const { breakPlanId: _drop, ...rest } = e;
            return [k, rest];
          }),
        )
      : o.entries;
    return { ...o, schemaVersion: 2, entries, breakPlans: {} };
  },
];

/** Loops from raw.schemaVersion up to SCHEMA_VERSION, then validateAppData.
 *  Throws SCHEMA_NEWER when raw is newer, INVALID_INPUT when malformed. */
export function migrate(raw: unknown): AppData {
  const version = schemaVersionOf(raw);
  if (version === undefined || !Number.isInteger(version) || version < 1) {
    throw new DomainError('INVALID_INPUT', 'schemaVersion');
  }
  if (version > SCHEMA_VERSION) throw new DomainError('SCHEMA_NEWER', version);
  let doc = raw;
  for (let v = version; v < SCHEMA_VERSION; v++) {
    const step = MIGRATIONS[v - 1];
    if (!step) throw new DomainError('INVALID_INPUT', `migration ${v} -> ${v + 1}`);
    doc = step(doc);
  }
  return validateAppData(doc);
}

/** Reads schemaVersion without validating; undefined when absent or not a number. */
export function schemaVersionOf(raw: unknown): number | undefined {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return undefined;
  const v = (raw as { schemaVersion?: unknown }).schemaVersion;
  return typeof v === 'number' && !Number.isNaN(v) ? v : undefined;
}
