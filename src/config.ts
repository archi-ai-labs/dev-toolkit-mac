// App-level constants. Domain defaults (thresholds, day start) live in
// domain/validation.ts#defaultSettings because domain imports nothing outside domain.
export const APP_NAME = 'Nếp';
export const APP_VERSION = '0.1.0';
export const STORAGE_PREFIX = 'nep:';
/** A picked backup larger than this is refused before it is read: reading and parsing hundreds of
 *  MB can run a phone tab out of memory. Backups are pretty-printed, about 300 B per check-in, so 20
 *  daily habits take about 2.2 MB a year; the cap leaves decades of room. */
export const MAX_BACKUP_BYTES = 100 * 1024 * 1024;
export { SCHEMA_VERSION } from './domain/types';
