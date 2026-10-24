import { DomainError } from './errors';
import { logicalDateOf } from './time';
import { SCHEMA_VERSION, type AppData } from './types';
import { validateAppData } from './validation';

// One pure function per schema step. A shipped migration is never edited.
// Adding a step: bump SCHEMA_VERSION, append the step here, add __fixtures__/v{N}.sample.json.
export type Migration = (prev: unknown) => unknown; // vN -> vN+1

const isObj = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/** Id of the run the v2 -> v3 step builds from the day as it was last saved (SPEC §14.3). */
export const BASELINE_RUN_ID = 'baseline';

/** v1.1 settings default; a v2 document without settings used it. */
const DEFAULT_DAY_START_MIN = 240;

const cmp = (a: unknown, b: unknown) => {
  const x = String(a);
  const y = String(b);
  return x < y ? -1 : x > y ? 1 : 0;
};

/** tzOffsetMin of the check-in with the newest loggedAt: the offset the person last logged in, which is
 *  the best guess for where the document was last saved. undefined when no check-in has both. */
export function newestCheckInOffset(checkIns: unknown): number | undefined {
  if (!isObj(checkIns)) return undefined;
  let newest: { ms: number; tz: number } | undefined;
  for (const c of Object.values(checkIns)) {
    if (!isObj(c) || typeof c.loggedAt !== 'string' || typeof c.tzOffsetMin !== 'number') continue;
    const ms = Date.parse(c.loggedAt);
    if (Number.isNaN(ms) || !Number.isFinite(c.tzOffsetMin)) continue;
    if (!newest || ms > newest.ms) newest = { ms, tz: c.tzOffsetMin };
  }
  return newest?.tz;
}

/** The v2 user's day as last saved, as the first run: non-archived entries in day order. Nothing when
 *  onboarding was not finished (completeOnboarding records it then) or the day has only bookends. */
function baselineRuns(o: Record<string, unknown>): Record<string, unknown> {
  const progress = isObj(o.progress) ? o.progress : {};
  if (progress.onboardingStep !== 'done' || !isObj(o.entries) || typeof o.updatedAt !== 'string') return {};
  const live = Object.values(o.entries)
    .filter(
      (e): e is Record<string, unknown> =>
        isObj(e) &&
        typeof e.id === 'string' &&
        typeof e.label === 'string' &&
        typeof e.order === 'number' &&
        // null is "absent" to the validator too.
        (e.archivedAt === undefined || e.archivedAt === null),
    )
    .sort((a, b) => (a.order as number) - (b.order as number) || cmp(a.createdAt, b.createdAt) || cmp(a.id, b.id));
  if (!live.some((e) => e.role === undefined)) return {};
  const tz = newestCheckInOffset(o.checkIns) ?? 0;
  const dayStart = isObj(o.settings) && typeof o.settings.dayStartMin === 'number' ? o.settings.dayStartMin : DEFAULT_DAY_START_MIN;
  // updatedAt, not ratedAt: the entries are as last saved, so later Sửa ngày edits are not dated back.
  const on = logicalDateOf(o.updatedAt, tz, dayStart);
  if (!on) return {};
  return {
    [BASELINE_RUN_ID]: {
      id: BASELINE_RUN_ID,
      kind: 'baseline',
      on,
      at: o.updatedAt,
      entries: live.map((e) => ({
        id: e.id,
        label: e.label,
        rating: e.rating === '+' || e.rating === '-' || e.rating === '=' ? e.rating : null,
        ...(e.role === 'wake' || e.role === 'sleep' ? { role: e.role } : {}),
      })),
    },
  };
}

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
  // v2 -> v3 (SPEC §14.3): weeklyReviews starts empty, and scorecardRuns holds the baseline run built
  // from the day as last saved (BASELINE_RUN_ID), so the first re-run has something to compare with.
  (prev) => {
    const o = prev as Record<string, unknown>;
    return { ...o, schemaVersion: 3, weeklyReviews: {}, scorecardRuns: baselineRuns(o) };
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
