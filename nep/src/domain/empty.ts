import { defaultProgress, defaultSettings } from './validation';
import { SCHEMA_VERSION, type AppData, type ISODateTime } from './types';

/** A fresh document. Bookends are created when the user enters O2 (commands.createBookends). */
export function emptyData(now: ISODateTime): AppData {
  return {
    schemaVersion: SCHEMA_VERSION,
    rev: 0,
    createdAt: now,
    updatedAt: now,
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
}
