import { create } from 'zustand';
import { APP_VERSION, STORAGE_PREFIX } from '../config';
import { vi } from '../copy/vi';
import { markExported } from '../domain/commands';
import { emptyData } from '../domain/empty';
import { DomainError, isDomainError } from '../domain/errors';
import { migrate, schemaVersionOf } from '../domain/migrations';
import { own } from '../domain/records';
import { checkInKey } from '../domain/rhythm';
import { makeDemoData } from '../domain/seed';
import { toDateKey } from '../domain/time';
import { SCHEMA_VERSION, type AppData, type HabitDraft, type ISODateTime } from '../domain/types';
import { defaultSettings, makeBackup, REV_RESTART, repairPlans } from '../domain/validation';
import { currentDate, makeCtx } from '../platform/clock';
import {
  broadcastRev,
  checkForAppUpdate,
  currentHash,
  exportJsonFile,
  onHashChange,
  onHide,
  onRemoteRev,
  onResume,
  registerServiceWorker,
  requestPersist,
} from '../platform/device';
import { isStandalone } from '../platform/env';
import { dataLivesInIndexedDB, legacyLocalStore, onLocalDataChange, openKV, type KVStore } from '../platform/kv';
import { apply, useAppStore, type Profile } from './appStore';
import { clearBreakDraft } from './breakDraftStore';
import { createDraftOf, useDraftStore } from './draftStore';
import { setUpdateReady, showToast, useUIStore } from './uiStore';

// Hydrate, debounced save, flush, cross-tab, backups, export/import. Architecture §5 with the
// SPEC §0 overrides (prefix 'nep:', copy "Sao lưu ra tệp"). Keys: SPEC §7 "Storage keys".
//
// Invariants:
// - Nothing is written while status is 'recovery' or 'readOnly': a document that failed to load is
//   never overwritten without the user choosing to.
// - A destructive step (import, start over) never runs unless the snapshot of what it replaces was
//   written: the copy is a precondition, not a best effort. The wipe is the exception: the user asked
//   for everything on the device to go, so it keeps no copy and removes the snapshots too.
// - A rev read from outside this tab (a stored value, an imported file) counts for at most
//   OUTSIDE_REV_CAP, so rev + 1 always advances and other tabs keep adopting newer revisions.
// - Every write goes through one queue, so a save, a cross-tab re-read and an import never interleave.
// - The draft is kept per profile: 'nep:draft' belongs to the real profile, the demo draft lives
//   under 'nep:draft:demo', so peeking at the demo never loses a real draft. Only the create draft
//   is ever stored (createDraftOf): a re-anchor session is in memory only.
// - A document that replaces another (profile switch, import, wipe, start over, read-only, recovery)
//   takes no wizard session along: the habit draft becomes the new profile's stored one, and the
//   in-memory plan draft (breakDraftStore) is dropped. A cross-tab refresh keeps both.
// - A document migrated from an older schema is stored back one rev higher, so a tab of the older
//   build that still holds it hears a rev above its own, re-reads, meets the newer schema and goes
//   read-only (SPEC §13.3, §14.3).
// - While the demo is open, the real document stays in memory (Session.real): a backup taken from
//   the demo is of the user's data, and real edits whose save was failing are not dropped.
// - A session on the localStorage store stops saving once another tab has moved the data into
//   IndexedDB (dataMovedAway): its saves would land in a copy no later launch reads.

export type SnapshotReason = 'premigrate' | 'preimport' | 'corrupt';

/** Why status is 'readOnly': storage holds a newer schema, or another tab moved this localStorage
 *  session's data into IndexedDB. ReadOnlyScreen words its title by it. */
export type ReadOnlyReason = 'newer' | 'moved';

const KEYS = {
  profile: `${STORAGE_PREFIX}profile`,
  data: (p: Profile) => `${STORAGE_PREFIX}data:${p}`,
  draft: (p: Profile) => (p === 'real' ? `${STORAGE_PREFIX}draft` : `${STORAGE_PREFIX}draft:demo`),
  backups: `${STORAGE_PREFIX}backup:`,
};

const SAVE_DEBOUNCE_MS = 300;
const RETRY_FIRST_MS = 5_000;
const RETRY_MAX_MS = 60_000;
const SNAPSHOTS_PER_REASON = 3;
/** Far above any real edit count, and well under 2^53, where rev + 1 stops changing and cross-tab
 *  sync freezes: a document that starts here counts up exactly for years. It is the value
 *  validateAppData restarts a frozen stored rev at, so a stored document and an import land on the
 *  same count. */
const OUTSIDE_REV_CAP = REV_RESTART;
/** localStorage keys a launch that fell back to it may have left: every copy of the user's data.
 *  The theme hint and the IndexedDB marker ('nep:kv') are not data and stay. */
const LEGACY_LOCAL_PREFIXES = [`${STORAGE_PREFIX}data:`, `${STORAGE_PREFIX}draft`, KEYS.backups, KEYS.profile];
/** A failed read at launch is tried again after these pauses before the recovery screen shows. */
const READ_RETRY_MS = [150, 500];
/** The update toast waits outside these flows, so a reload never interrupts them. */
const UPDATE_TOAST_BLOCKED = ['#/new/', '#/onboarding', '#/break/new/', '#/review/', '#/scorecard/again'];

type Timer = ReturnType<typeof setTimeout>;

interface Session {
  kv: KVStore;
  /** The store passed to initPersistence, if any; "Thử lại" reuses it instead of opening storage again. */
  injected?: KVStore;
  /** The document object last written to (or read from) storage for the current profile. */
  lastSavedData: AppData | null;
  lastSavedDraft: HabitDraft | null;
  dataTimer?: Timer;
  draftTimer?: Timer;
  retryTimer?: Timer;
  retryDelay: number;
  queue: Promise<void>;
  unsubs: (() => void)[];
  corruptSnapshotSaved: boolean;
  /** The real document while the demo profile is loaded; `saved` is false when it is not yet in storage. */
  real: { data: AppData; saved: boolean } | null;
  /** The IndexedDB marker as this session found it at launch (see dataMovedAway). */
  markerAtLaunch: boolean;
  /** Set once this localStorage session found its data moved into IndexedDB; it never saves again. */
  moved: boolean;
  /** Set when adoptLegacyLocal's write did not land: the localStorage copies go after the first
   *  later write of the real document that does (clearAdoptedCopies). Only an IndexedDB session
   *  adopts, so only one sets it. */
  adoptedCopiesLeft: boolean;
  /** Set when honourOldWipe could not list the prewipe keys, even after retries. Whether the user
   *  wiped after the localStorage document's last edit is then unknown, so this launch neither adopts
   *  that document nor deletes a prewipe key; the next launch checks again. */
  wipeUnknown: boolean;
  /** When the service worker last asked the host for a new version (launch, then resumes). */
  lastUpdateCheck: number;
}

let session: Session | null = null;
const readOnlyReasonStore = create<{ reason: ReadOnlyReason }>(() => ({ reason: 'newer' }));

/** Why the app is read-only, for ReadOnlyScreen. Set before status turns 'readOnly'. */
export const useReadOnlyReason = (): ReadOnlyReason => readOnlyReasonStore((st) => st.reason);

// ---------- reading ----------

type Loaded =
  | { kind: 'ok'; data: AppData; raw: string; migrated: boolean; /** schema it was stored with */ from: number }
  | { kind: 'missing' }
  | { kind: 'corrupt'; raw: string }
  | { kind: 'newer' }
  | { kind: 'unreadable' };

/** JSON.parse -> version check -> migrate (which validates). Pure apart from the parse. */
function decode(raw: string): Loaded {
  try {
    const parsed: unknown = JSON.parse(raw);
    const version = schemaVersionOf(parsed);
    if (version !== undefined && version > SCHEMA_VERSION) return { kind: 'newer' };
    const data = migrate(parsed);
    const from = version ?? SCHEMA_VERSION;
    return { kind: 'ok', data, raw, migrated: from < SCHEMA_VERSION, from };
  } catch (e) {
    return isDomainError(e, 'SCHEMA_NEWER') ? { kind: 'newer' } : { kind: 'corrupt', raw };
  }
}

async function readDocument(kv: KVStore, profile: Profile): Promise<Loaded> {
  let raw: string | undefined;
  try {
    raw = await kv.get(KEYS.data(profile));
  } catch {
    return { kind: 'unreadable' };
  }
  return raw === undefined ? { kind: 'missing' } : decode(raw);
}

/** readDocument, tried again after short pauses while storage throws (a transient IO error). */
async function readDocumentPatiently(kv: KVStore, profile: Profile): Promise<Loaded> {
  let loaded = await readDocument(kv, profile);
  for (const ms of READ_RETRY_MS) {
    if (loaded.kind !== 'unreadable') break;
    await new Promise((r) => setTimeout(r, ms));
    loaded = await readDocument(kv, profile);
  }
  return loaded;
}

async function storedRaw(kv: KVStore, profile: Profile): Promise<string | undefined> {
  try {
    return await kv.get(KEYS.data(profile));
  } catch {
    return undefined;
  }
}

/** Like storedRaw, but a failed read is an error rather than "nothing stored": a destructive step
 *  must not mistake an unreadable value for an absent one. */
async function storedRawOrThrow(kv: KVStore, profile: Profile): Promise<string | undefined> {
  try {
    return await kv.get(KEYS.data(profile));
  } catch {
    throw new Error('the stored document could not be read');
  }
}

async function readProfile(kv: KVStore): Promise<Profile> {
  try {
    return (await kv.get(KEYS.profile)) === 'demo' ? 'demo' : 'real';
  } catch {
    return 'real';
  }
}

/** Shape check only: the wizard re-validates every step against the current data. */
function parseDraft(raw: string): HabitDraft | null {
  try {
    const v = JSON.parse(raw) as Partial<HabitDraft> | null;
    if (!v || typeof v !== 'object') return null;
    if (v.mode !== 'create' && v.mode !== 'reanchor') return null;
    if (!v.laws || typeof v.laws !== 'object' || !Array.isArray(v.dismissed)) return null;
    if (typeof v.startedAt !== 'string') return null;
    return v as HabitDraft;
  } catch {
    return null;
  }
}

async function readDraft(kv: KVStore, profile: Profile): Promise<HabitDraft | null> {
  try {
    const raw = await kv.get(KEYS.draft(profile));
    if (raw === undefined) return null;
    const draft = parseDraft(raw);
    // A re-anchor draft (saved by an earlier build) belongs to a session that ended with the app;
    // shown on Ngày it would read as a habit being added.
    if (draft?.mode === 'create') return draft;
    await kv.del(KEYS.draft(profile));
    return null;
  } catch {
    return null;
  }
}

/** rev of a stored document, without validating it; 0 when unknown, at most OUTSIDE_REV_CAP. */
function revOf(raw: string | undefined): number {
  if (raw === undefined) return 0;
  try {
    const rev = (JSON.parse(raw) as { rev?: unknown } | null)?.rev;
    return typeof rev === 'number' && Number.isFinite(rev) ? Math.min(rev, OUTSIDE_REV_CAP) : 0;
  } catch {
    return 0;
  }
}

/** updatedAt of a stored document in ms, without validating it; NaN when unknown. Compared as a
 *  time, not as a string: an imported or migrated updatedAt need not be a UTC 'Z' string. */
function editedAtOf(raw: string | undefined): number {
  if (raw === undefined) return NaN;
  try {
    const at = (JSON.parse(raw) as { updatedAt?: unknown } | null)?.updatedAt;
    return typeof at === 'string' ? Date.parse(at) : NaN;
  } catch {
    return NaN;
  }
}

const freshCtx = () => makeCtx(defaultSettings().dayStartMin);

/** A migrated document as it is stored back: one rev higher (see the invariants above). */
const bumpRev = (data: AppData): AppData => ({ ...data, rev: data.rev + 1 });

/** `adopted`, a document an older build saved, with the plans this tab holds: that build can neither
 *  see nor remove a plan, so its empty breakPlans says nothing about them. A plan whose entry it no
 *  longer has goes; repairPlans settles the rest (an archived entry ends its plan, a missing cue,
 *  identity or replacement is dropped). */
function withPlans(adopted: AppData, plans: AppData['breakPlans']): AppData {
  const kept = Object.fromEntries(Object.entries(plans).filter(([, p]) => own(adopted.entries, p.entryId)));
  return { ...adopted, breakPlans: repairPlans(adopted.entries, kept, adopted.habits, adopted.identities) };
}

/** `adopted`, a document a v1.1 build saved, with the v1.2 records this tab holds (SPEC §14.3): that
 *  build drops the weekly reviews, the Scorecard runs, the review dismissal, the day's feel ask and
 *  every feel when it saves, so its document says nothing about them. A feel stays only on a check-in that is still
 *  done there. The migration built a baseline run from that document; the runs this tab holds are
 *  older and win, unless there are none. */
function withReflection(adopted: AppData, mine: AppData): AppData {
  const checkIns = { ...adopted.checkIns };
  for (const c of Object.values(mine.checkIns)) {
    if (c.status !== 'done' || (c.feel === undefined && c.feelAsked === undefined)) continue;
    const key = checkInKey(c.habitId, c.date);
    const theirs = checkIns[key];
    if (theirs?.status !== 'done') continue;
    checkIns[key] = { ...theirs, ...(c.feel ? { feel: c.feel } : {}), ...(c.feelAsked ? { feelAsked: true } : {}) };
  }
  const { reviewDismissedWeek, feelAskedOn } = mine.progress;
  return {
    ...adopted,
    checkIns,
    weeklyReviews: mine.weeklyReviews,
    scorecardRuns: Object.keys(mine.scorecardRuns).length > 0 ? mine.scorecardRuns : adopted.scorecardRuns,
    progress: {
      ...adopted.progress,
      ...(reviewDismissedWeek ? { reviewDismissedWeek } : {}),
      ...(feelAskedOn ? { feelAskedOn } : {}),
    },
  };
}

/** What a tab of an older build could neither see nor remove, kept from this tab's document: the
 *  plans before schema 2, the reflection records before schema 3. */
function withUnseen(adopted: AppData, mine: AppData, from: number): AppData {
  const planned = from < 2 ? withPlans(adopted, mine.breakPlans) : adopted;
  return from < 3 ? withReflection(planned, mine) : planned;
}

// ---------- writing ----------

function enqueue(s: Session, task: () => Promise<void>): Promise<void> {
  const run = s.queue.then(task);
  s.queue = run.catch(() => {});
  return run;
}

function scheduleDataSave(s: Session): void {
  clearTimeout(s.dataTimer);
  s.dataTimer = setTimeout(() => {
    s.dataTimer = undefined;
    void enqueue(s, () => writeData(s));
  }, SAVE_DEBOUNCE_MS);
}

function scheduleDraftSave(s: Session): void {
  clearTimeout(s.draftTimer);
  s.draftTimer = setTimeout(() => {
    s.draftTimer = undefined;
    void enqueue(s, () => writeDraft(s));
  }, SAVE_DEBOUNCE_MS);
}

/** After a failed write, retry with backoff even if nothing else changes, so a transient IO
 *  error clears the error banner by itself. */
function scheduleRetry(s: Session): void {
  if (s.retryTimer) return;
  s.retryTimer = setTimeout(() => {
    s.retryTimer = undefined;
    s.retryDelay = Math.min(s.retryDelay * 2, RETRY_MAX_MS);
    void enqueue(s, () => writeData(s));
  }, s.retryDelay);
}

function clearTimers(s: Session): void {
  clearTimeout(s.dataTimer);
  clearTimeout(s.draftTimer);
  clearTimeout(s.retryTimer);
  s.dataTimer = s.draftTimer = s.retryTimer = undefined;
}

async function writeData(s: Session): Promise<void> {
  if (session !== s) return;
  // Only a localStorage session can be left behind, and only it pays the check's read.
  if (s.kv.kind === 'localstorage' && ((await stopIfMoved(s)) || session !== s)) return;
  const realSaved = await writeParkedReal(s);
  if (session !== s) return;
  const st = useAppStore.getState();
  if (st.status !== 'ready' || st.data === s.lastSavedData) return;
  const { data, profile } = st;
  // While in error, keep showing the error until a write actually succeeds.
  if (st.saveState !== 'error') useAppStore.setState({ saveState: 'saving' });
  try {
    await s.kv.set(KEYS.data(profile), JSON.stringify(data));
  } catch {
    if (session !== s) return;
    useAppStore.setState({ saveState: 'error' });
    scheduleRetry(s);
    return;
  }
  if (session !== s) return;
  s.lastSavedData = data;
  if (realSaved) {
    s.retryDelay = RETRY_FIRST_MS;
    clearTimeout(s.retryTimer);
    s.retryTimer = undefined;
  }
  useAppStore.setState({ saveState: 'idle' });
  broadcastRev(data.rev, profile);
  // A draft removal waits for the document that absorbed it (see writeDraft).
  await writeDraft(s);
  if (profile === 'real') await clearAdoptedCopies(s);
}

/** While the demo is open, keeps trying to store a real document whose save was failing when the
 *  user left it. Returns false while that write is still failing (a retry is scheduled). */
async function writeParkedReal(s: Session): Promise<boolean> {
  const real = s.real;
  if (!real || real.saved || useAppStore.getState().profile !== 'demo') return true;
  // Another tab may have saved the real profile since: last writer wins, as for refreshFromStorage.
  const stored = await readDocument(s.kv, 'real');
  if (session !== s || s.real !== real) return true;
  if (stored.kind === 'ok' && stored.data.rev >= real.data.rev) {
    s.real = { data: stored.data, saved: true };
    return true;
  }
  try {
    await s.kv.set(KEYS.data('real'), JSON.stringify(real.data));
  } catch {
    if (session === s) scheduleRetry(s);
    return false;
  }
  if (session !== s || s.real !== real) return true;
  s.real = { data: real.data, saved: true };
  broadcastRev(real.data.rev, 'real');
  await clearAdoptedCopies(s);
  return true;
}

async function writeDraft(s: Session): Promise<void> {
  if (session !== s) return;
  if (s.kv.kind === 'localstorage' && ((await stopIfMoved(s)) || session !== s)) return;
  if (useAppStore.getState().status !== 'ready') return;
  const draft = createDraftOf(useDraftStore.getState());
  if (draft === s.lastSavedDraft) return;
  // A wizard commit puts the habit in the document and clears the draft at once. Until that
  // document is stored, the stored draft is the only copy of the user's input: keep it.
  if (draft === null && useAppStore.getState().data !== s.lastSavedData) return;
  const key = KEYS.draft(useAppStore.getState().profile);
  try {
    if (draft) await s.kv.set(key, JSON.stringify(draft));
    else await s.kv.del(key);
    if (session === s) s.lastSavedDraft = draft;
  } catch {
    // The draft is a convenience; the next change tries again.
  }
}

/** Writes a raw snapshot under nep:backup:<reason>:<iso> and keeps the newest 3 for that reason. */
async function snapshot(kv: KVStore, reason: SnapshotReason, raw: string): Promise<boolean> {
  const prefix = `${KEYS.backups}${reason}:`;
  let existing: string[];
  try {
    existing = await kv.keys(prefix);
  } catch {
    existing = [];
  }
  // ISO timestamps sort chronologically; bump by 1 ms on a collision so no snapshot overwrites another.
  const taken = new Set(existing);
  let at = currentDate().getTime();
  while (taken.has(`${prefix}${new Date(at).toISOString()}`)) at += 1;
  const key = `${prefix}${new Date(at).toISOString()}`;
  // A full store refuses the copy, and so the step that needs it. Older snapshots are not given up
  // to make room: the step's own write would then fail for want of the same room, after its refusal
  // could no longer be clean, and neither store says how much room is left.
  try {
    await kv.set(key, raw);
  } catch {
    return false;
  }
  // Prune among the older keys only: after the clock moved back, the key just written can sort
  // first, and it is the one copy this call exists to keep.
  const stale = [...existing].sort().slice(0, Math.max(0, existing.length - (SNAPSHOTS_PER_REASON - 1)));
  for (const k of stale) await kv.del(k).catch(() => {});
  return true;
}

/** Removes the 'prewipe' copies only an older build's wipe wrote (SnapshotReason has no 'prewipe'
 *  now, so nothing rotates them out) and no screen reads: each holds data the user asked to delete.
 *  From the store in use, and from localStorage too when that is not it, since a wipe on a launch
 *  that fell back there left its copy there. Every other key stays: the localStorage document may
 *  still be adopted (adoptLegacyLocal), or be another tab's live store. One that such a wipe came
 *  after was already removed (honourOldWipe), since these keys are the only sign of the wipe. */
async function deleteOldWipeCopies(s: Session): Promise<void> {
  const prefix = `${KEYS.backups}prewipe:`;
  const stores = s.kv.kind === 'localstorage' ? [s.kv] : [s.kv, legacyLocalStore()];
  for (const kv of stores) {
    if (!kv) continue;
    const keys = await kv.keys(prefix).catch(() => [] as string[]);
    for (const k of keys) await kv.del(k).catch(() => {});
  }
}

/** Removes every snapshot (not a secure erase; see wipeAll). */
async function deleteSnapshots(kv: KVStore): Promise<void> {
  const keys = await kv.keys(KEYS.backups).catch(() => [] as string[]);
  for (const k of keys) await kv.del(k).catch(() => {});
}

/** Removes what a launch that fell back to localStorage left there (LEGACY_LOCAL_PREFIXES); for when
 *  the store in use is another one. */
async function clearLegacyLocal(): Promise<void> {
  const ls = legacyLocalStore();
  if (!ls) return;
  for (const prefix of LEGACY_LOCAL_PREFIXES) {
    const keys = await ls.keys(prefix).catch(() => [] as string[]);
    for (const k of keys) await ls.del(k).catch(() => {});
  }
}

/** The localStorage copies adoptLegacyLocal could not remove because its write failed go after the
 *  first later write of the real document that lands, from writeData, writeAndAdopt (an import) or,
 *  while the demo is open, writeParkedReal. Kept, they would open as the user's data, older than IndexedDB's, on a later
 *  launch that falls back to localStorage, and that launch's edits would be stranded there. */
async function clearAdoptedCopies(s: Session): Promise<void> {
  if (!s.adoptedCopiesLeft || session !== s) return;
  s.adoptedCopiesLeft = false;
  await clearLegacyLocal();
}

/** An older build's wipe wrote a 'prewipe' copy and the empty document into its store and never
 *  touched localStorage, so a document a fallback launch had left there stayed (adoptLegacyLocal).
 *  When the newest prewipe key, in either store, is later than that document's last edit, the user
 *  asked for it to go: its copies are removed before deleteOldWipeCopies takes away the only sign of
 *  the wipe, so no later path adopts it (this launch, leaving the demo it opened into, the next
 *  launch). A wipe older than that edit says nothing about the document, which may still be adopted.
 *  Runs first on a launch whatever profile opens, and only where localStorage is not the store in
 *  use, as for deleteOldWipeCopies. */
async function honourOldWipe(s: Session): Promise<void> {
  if (s.kv.kind === 'localstorage') return;
  const ls = legacyLocalStore();
  // Listing reads no value: a launch with no document left in localStorage, nearly every one, stops
  // here without a call to IndexedDB.
  if (!ls || (await ls.keys(KEYS.data('real')).catch(() => [] as string[])).length === 0) return;
  const prefix = `${KEYS.backups}prewipe:`;
  const wipes: number[] = [];
  for (const kv of [s.kv, ls]) {
    const keys = await listPatiently(kv, prefix);
    if (session !== s) return;
    // A listing that keeps failing is not "no wipe": adopting then would bring back what the user
    // deleted, and deleteOldWipeCopies would remove the only sign of it.
    if (!keys) {
      s.wipeUnknown = true;
      return;
    }
    for (const k of keys) wipes.push(Date.parse(k.slice(prefix.length)));
  }
  const wipedAt = Math.max(-Infinity, ...wipes.filter(Number.isFinite));
  if (wipedAt === -Infinity) return;
  const raw = await ls.get(KEYS.data('real')).catch(() => undefined);
  // An undated document does not decode, so it is never adopted and is left alone.
  if (session !== s || !(wipedAt > editedAtOf(raw))) return;
  await clearLegacyLocal();
}

/** kv.keys(prefix), tried again after short pauses while storage throws; undefined when it never
 *  answers. */
async function listPatiently(kv: KVStore, prefix: string): Promise<string[] | undefined> {
  for (const ms of [0, ...READ_RETRY_MS]) {
    if (ms) await new Promise((r) => setTimeout(r, ms));
    try {
      return await kv.keys(prefix);
    } catch {
      // tried again below
    }
  }
  return undefined;
}

/** snapshot, or throw: the destructive step that follows is only allowed with its copy in place. */
async function snapshotOrThrow(kv: KVStore, reason: SnapshotReason, raw: string): Promise<void> {
  if (!(await snapshot(kv, reason, raw))) throw new Error(`the ${reason} snapshot could not be written`);
}

/** A document that replaces another drops the wizard sessions made on the old one: `draft` is the
 *  new profile's stored habit draft (or none), and the plan draft, which names an entry of the old
 *  document, goes. */
function resetDrafts(draft: HabitDraft | null): void {
  useDraftStore.setState({ draft, stash: null });
  clearBreakDraft();
}

/** Writes a whole document now (outside the debounce) and adopts it. Returns false when the
 *  write failed; the document is still adopted in memory and retried like any failed save. */
async function writeAndAdopt(s: Session, profile: Profile, data: AppData): Promise<boolean> {
  let ok = true;
  try {
    await s.kv.set(KEYS.data(profile), JSON.stringify(data));
  } catch {
    ok = false;
  }
  if (session !== s) return ok;
  s.lastSavedData = ok ? data : null;
  s.lastSavedDraft = null;
  if (profile === 'real') s.real = null;
  useAppStore.setState({
    status: 'ready',
    profile,
    data,
    undo: null,
    corruptRaw: undefined,
    saveState: ok ? 'idle' : 'error',
  });
  resetDrafts(null);
  if (ok) broadcastRev(data.rev, profile);
  else scheduleRetry(s);
  // An import that lands is a write of the real document like any other (clearAdoptedCopies).
  if (ok && profile === 'real') await clearAdoptedCopies(s);
  return ok;
}

async function setStoredProfile(kv: KVStore, p: Profile): Promise<void> {
  await kv.set(KEYS.profile, p).catch(() => {});
}

/** The demo is rebuilt for the day it is opened, so its rhythm states always read as intended. */
async function discardDemo(kv: KVStore): Promise<void> {
  await kv.del(KEYS.data('demo')).catch(() => {});
  await kv.del(KEYS.draft('demo')).catch(() => {});
}

// ---------- loading into the store ----------

function commitReady(s: Session, profile: Profile, data: AppData, draft: HabitDraft | null, saved: boolean): void {
  // Set before the store update, so the autosave subscription sees nothing new to write.
  s.lastSavedData = saved ? data : null;
  s.lastSavedDraft = draft;
  if (profile === 'real') s.real = null;
  useAppStore.setState({ status: 'ready', profile, data, undo: null, corruptRaw: undefined, saveState: 'idle' });
  resetDrafts(draft);
}

function enterReadOnly(s: Session, profile: Profile, reason: ReadOnlyReason = 'newer'): void {
  clearTimers(s);
  readOnlyReasonStore.setState({ reason });
  useAppStore.setState({ status: 'readOnly', profile, undo: null });
  resetDrafts(null);
  // Only a newer schema needs the newer build; data moved away needs a reload of this one.
  if (reason === 'newer') checkForAppUpdate();
}

/** True when this session runs on the localStorage store and another tab has since moved its data
 *  into IndexedDB: that tab opened IndexedDB (the marker this launch did not find is now set), or it
 *  adopted the document and removed it here (adoptLegacyLocal; a wipe there removes it too). In a
 *  tab on localStorage only, nothing removes the real document once stored. rev cannot tell: the
 *  adoption keeps the document's rev, so this tab hears nothing above its own. */
async function dataMovedAway(s: Session): Promise<boolean> {
  if (s.kv.kind !== 'localstorage') return false;
  if (!s.markerAtLaunch && dataLivesInIndexedDB()) return true;
  const st = useAppStore.getState();
  const hadReal = st.profile === 'real' ? s.lastSavedData !== null : s.real?.saved === true;
  if (!hadReal) return false;
  try {
    return (await s.kv.get(KEYS.data('real'))) === undefined;
  } catch {
    return false;
  }
}

/** Once the data moved away (dataMovedAway), this session never saves again: its edits would go to
 *  a copy no later launch reads, lost without a word. It goes read-only and asks for a reload, which
 *  opens the data where it now is. Unsaved edits of this tab are dropped, as when another tab's newer
 *  revision is adopted. Returns true from then on. */
async function stopIfMoved(s: Session): Promise<boolean> {
  if (s.moved) return true;
  // Only a ready session saves by itself: the recovery screen writes only on the user's choice, and
  // read-only never does.
  if (useAppStore.getState().status !== 'ready' || !(await dataMovedAway(s))) return false;
  if (session !== s || useAppStore.getState().status !== 'ready') return false;
  s.moved = true;
  enterReadOnly(s, useAppStore.getState().profile, 'moved');
  return true;
}

/** The parked real document is used on the way back from the demo when storage has nothing better:
 *  its save was still failing, or the stored value is gone or broken. */
function preferParked(parked: Session['real'], loaded: Loaded): parked is { data: AppData; saved: boolean } {
  if (!parked) return false;
  if (loaded.kind === 'ok') return !parked.saved && parked.data.rev > loaded.data.rev;
  return loaded.kind === 'missing' || loaded.kind === 'corrupt';
}

/** The real document as stored, kept in memory for a launch that opens straight into the demo.
 *  One stored by an older build is migrated here, as a launch into the real profile would do: its
 *  premigrate snapshot is of the user's data, and the migrated document is stored from the demo
 *  (writeParkedReal). */
async function readParkedReal(s: Session): Promise<Session['real']> {
  const loaded = await readDocument(s.kv, 'real');
  if (loaded.kind !== 'ok') return null;
  if (!loaded.migrated) return { data: loaded.data, saved: true };
  await snapshot(s.kv, 'premigrate', loaded.raw);
  return { data: bumpRev(loaded.data), saved: false };
}

/** A document no one has used: onboarding not finished, and not one record of any kind. It is what
 *  an older build stored on its first launch with a working IndexedDB (see adoptLegacyLocal). */
function untouched(data: AppData): boolean {
  const records = [
    data.identities,
    data.entries,
    data.habits,
    data.checkIns,
    data.breakPlans,
    data.weeklyReviews,
    data.scorecardRuns,
  ];
  return data.progress.onboardingStep !== 'done' && records.every((r) => Object.keys(r).length === 0);
}

/** IndexedDB opened and holds no document, but localStorage does: an earlier launch fell back to it
 *  (an IndexedDB open that hung, kv.ts) and the user kept going there. That document is stored into
 *  IndexedDB like any save, and once it is there the localStorage copies go, so the data neither
 *  hides behind onboarding nor outlives a wipe. A value that does not decode is left alone. While
 *  the write is failing the copies stay, and they go after the first later write that lands
 *  (clearAdoptedCopies); the wipe still removes them. A document an older build's wipe came after
 *  is never met here: honourOldWipe removed it at launch. Returns false when nothing was adopted.
 *
 *  `replacing` is the raw IndexedDB document when there is one, which must be untouched: an older
 *  build met the empty IndexedDB with onboarding and stored that first-run document, stranding the
 *  user's data in localStorage. Such a document holds nothing, so a localStorage document whose
 *  onboarding is done replaces it, one rev above both (capped, as every rev read from outside the
 *  tab) so an open tab adopts it. One the user already filled again on that build holds records and
 *  is never replaced: two documents cannot be merged by guesswork. */
async function adoptLegacyLocal(s: Session, replacing?: string): Promise<boolean> {
  const ls = legacyLocalStore();
  if (!ls || s.wipeUnknown) return false;
  const loaded = await readDocument(ls, 'real');
  if (session !== s || loaded.kind !== 'ok') return false;
  if (replacing !== undefined && loaded.data.progress.onboardingStep !== 'done') return false;
  if (loaded.migrated) await snapshot(s.kv, 'premigrate', loaded.raw);
  const own = await readDraft(s.kv, 'real');
  const draft = own ?? (await readDraft(ls, 'real'));
  if (session !== s) return false;
  const data =
    replacing !== undefined
      ? { ...loaded.data, rev: Math.max(revOf(replacing), revOf(loaded.raw)) + 1 }
      : loaded.migrated
        ? bumpRev(loaded.data)
        : loaded.data;
  commitReady(s, 'real', data, draft, false);
  // A draft from localStorage is not in IndexedDB yet: writeData stores it after the document.
  if (!own) s.lastSavedDraft = null;
  await enqueue(s, () => writeData(s));
  if (session !== s) return true;
  if (s.lastSavedData === data) await clearLegacyLocal();
  else s.adoptedCopiesLeft = true;
  return true;
}

/** Loads one profile's document and draft into the stores and sets status. */
async function loadProfile(s: Session, profile: Profile): Promise<void> {
  const loaded = await readDocumentPatiently(s.kv, profile);
  if (session !== s) return;
  const ctx = freshCtx();

  if (profile === 'demo') {
    s.real ??= await readParkedReal(s);
    if (session !== s) return;
    // Demo data is disposable: anything unusable is simply rebuilt, and so is a demo stored by an
    // older build, which lacks the newer sample data (plans P1 and P2, SPEC §13.8).
    if (loaded.kind !== 'newer' && (loaded.kind !== 'ok' || loaded.migrated)) {
      let demo = makeDemoData(ctx.today, ctx.newId, ctx.now);
      // Above the demo it replaces, so a tab of the older build still on that one goes read-only.
      if (loaded.kind === 'ok') demo = { ...demo, rev: Math.max(demo.rev, loaded.data.rev + 1) };
      commitReady(s, profile, demo, null, false);
      await enqueue(s, () => writeData(s));
      return;
    }
  }

  const parked = profile === 'real' ? s.real : null;
  if (preferParked(parked, loaded)) {
    if (loaded.kind === 'corrupt') await snapshot(s.kv, 'corrupt', loaded.raw);
    const draft = await readDraft(s.kv, profile);
    if (session !== s) return;
    commitReady(s, profile, parked.data, draft, false);
    await enqueue(s, () => writeData(s));
    return;
  }

  switch (loaded.kind) {
    case 'ok': {
      // A user an older build stranded (adoptLegacyLocal). The untouched check comes first, so the
      // localStorage read happens only until the IndexedDB document holds anything: that document
      // is the marker that the check ran. A launch straight into the demo keeps the IndexedDB
      // document behind it as it is (readParkedReal), so a backup from there has the empty one; the
      // check runs when the user leaves the demo, which loads the real profile here.
      if (profile === 'real' && s.kv.kind === 'indexeddb' && untouched(loaded.data)) {
        if ((await adoptLegacyLocal(s, loaded.raw)) || session !== s) return;
      }
      if (loaded.migrated) await snapshot(s.kv, 'premigrate', loaded.raw);
      const draft = await readDraft(s.kv, profile);
      if (session !== s) return;
      commitReady(s, profile, loaded.migrated ? bumpRev(loaded.data) : loaded.data, draft, !loaded.migrated);
      // A launch into the demo may also hold a real document to store (readParkedReal).
      if (loaded.migrated || s.real?.saved === false) await enqueue(s, () => writeData(s));
      return;
    }
    case 'missing': {
      if ((s.kv.kind === 'localstorage' || s.kv.kind === 'memory') && dataLivesInIndexedDB()) {
        // IndexedDB held this user's data on an earlier launch but did not open now. The empty
        // fallback store is not a first run: onboarding here would hide the data and split it in two.
        enterRecovery(profile, undefined);
        return;
      }
      if (profile === 'real' && s.kv.kind === 'indexeddb' && (await adoptLegacyLocal(s))) return;
      if (session !== s) return;
      const draft = await readDraft(s.kv, profile);
      if (session !== s) return;
      commitReady(s, profile, emptyData(ctx.now), draft, false);
      await enqueue(s, () => writeData(s));
      return;
    }
    case 'corrupt': {
      s.corruptSnapshotSaved = await snapshot(s.kv, 'corrupt', loaded.raw);
      if (session !== s) return;
      enterRecovery(profile, loaded.raw);
      return;
    }
    case 'unreadable':
      enterRecovery(profile, undefined);
      return;
    case 'newer':
      enterReadOnly(s, profile);
      return;
  }
}

function enterRecovery(profile: Profile, raw: string | undefined): void {
  useAppStore.setState({
    status: 'recovery',
    profile,
    data: emptyData(freshCtx().now),
    corruptRaw: raw,
    undo: null,
    saveState: 'idle',
  });
  resetDrafts(null);
}

/** A tab on the recovery screen leaves it when storage now holds a document it can use: another
 *  tab restored or started over, or a read error has cleared. Nothing is snapshotted or written. */
async function recheckRecovery(s: Session): Promise<void> {
  const st = useAppStore.getState();
  if (session !== s || st.status !== 'recovery') return;
  const loaded = await readDocument(s.kv, st.profile);
  if (session !== s || useAppStore.getState().status !== 'recovery') return;
  if (loaded.kind === 'ok' || loaded.kind === 'newer') await loadProfile(s, st.profile);
}

/** Cross-tab and resume: adopt the stored document when another tab saved a newer revision.
 *  Last writer wins; this tab's unsaved edits (an older rev) are dropped. A document saved by a tab
 *  of an older build keeps what that build cannot see (withUnseen) and is stored back at once,
 *  migrated and one rev higher, so that tab goes read-only before it saves again. */
function refreshFromStorage(s: Session): Promise<void> {
  return enqueue(s, async () => {
    const before = useAppStore.getState();
    if (session !== s || before.status !== 'ready') return;
    const loaded = await readDocument(s.kv, before.profile);
    const now = useAppStore.getState();
    if (session !== s || now.status !== 'ready' || now.profile !== before.profile) return;
    if (loaded.kind === 'newer') {
      enterReadOnly(s, now.profile);
      return;
    }
    if (loaded.kind !== 'ok' || loaded.data.rev <= now.data.rev) return;
    clearTimeout(s.dataTimer);
    s.dataTimer = undefined;
    if (loaded.migrated) {
      s.lastSavedData = null;
      useAppStore.setState({ data: bumpRev(withUnseen(loaded.data, now.data, loaded.from)), undo: null, saveState: 'idle' });
      await writeData(s);
      return;
    }
    s.lastSavedData = loaded.data;
    useAppStore.setState({ data: loaded.data, undo: null, saveState: 'idle' });
  });
}

// ---------- update toast ----------

function offerUpdate(reload: () => void): void {
  setUpdateReady(reload);
  let shown = false;
  const unsubs: (() => void)[] = [];
  const tryShow = () => {
    if (shown) return;
    if (useAppStore.getState().status !== 'ready') return;
    if (UPDATE_TOAST_BLOCKED.some((p) => currentHash().startsWith(p))) return;
    // Never replace a toast the user may still need (an undo, for instance).
    if (useUIStore.getState().toast) return;
    shown = true;
    unsubs.forEach((u) => u());
    showToast({ text: vi.status.update.text, tone: 'info', actions: [{ label: vi.status.update.reload, onClick: reload }] });
  };
  unsubs.push(
    onHashChange(tryShow),
    useUIStore.subscribe((st) => {
      if (!st.toast) tryShow();
    }),
    useAppStore.subscribe((st, prev) => {
      if (st.status !== prev.status) tryShow();
    }),
  );
  tryShow();
}

/** A home-screen app is resumed far more often than launched, and a resume never navigates, so the
 *  browser's own update check does not run: ask on resume, at most once an hour. */
const UPDATE_CHECK_EVERY_MS = 60 * 60 * 1000;

function checkForUpdateOnResume(s: Session): void {
  const now = currentDate().getTime();
  if (now - s.lastUpdateCheck < UPDATE_CHECK_EVERY_MS) return;
  s.lastUpdateCheck = now;
  checkForAppUpdate();
}

// ---------- subscriptions ----------

function startSubscriptions(s: Session): void {
  s.unsubs.push(
    useAppStore.subscribe((st, prev) => {
      if (st.data === prev.data) return;
      if (st.status === 'ready' && st.data !== s.lastSavedData) scheduleDataSave(s);
      const finishedOnboarding =
        prev.data.progress.onboardingStep !== 'done' && st.data.progress.onboardingStep === 'done';
      if (finishedOnboarding && st.profile === 'real' && st.status === 'ready') void requestPersist();
    }),
    useDraftStore.subscribe((st, prev) => {
      const draft = createDraftOf(st);
      if (draft !== createDraftOf(prev) && draft !== s.lastSavedDraft) scheduleDraftSave(s);
    }),
    onHide(() => void flush()),
    onResume(() => {
      checkForUpdateOnResume(s);
      void (useAppStore.getState().status === 'recovery' ? recheckRecovery(s) : refreshFromStorage(s));
    }),
    onRemoteRev((rev, profile) => {
      const st = useAppStore.getState();
      if (profile !== st.profile) return;
      if (st.status === 'recovery') void recheckRecovery(s);
      else if (rev > st.data.rev) void refreshFromStorage(s);
    }),
  );
  // Told at once rather than at the next save: a tab left open on a screen saves nothing to check by.
  if (s.kv.kind === 'localstorage') s.unsubs.push(onLocalDataChange(() => void stopIfMoved(s)));
}

function requireSession(): Session {
  if (!session) throw new Error('persistence is not initialised');
  return session;
}

function assertWritable(): void {
  if (useAppStore.getState().status === 'readOnly') throw new DomainError('INVALID_INPUT', 'readOnly');
}

/** flush, then assertWritable again: the flush may have found the data moved away (stopIfMoved),
 *  and the step that follows writes to the store left behind. */
async function flushWritable(): Promise<void> {
  assertWritable();
  await flush();
  assertWritable();
}

// ---------- public API ----------

/** openKV() (or the given store), hydrate data + draft, then start autosave (300 ms debounce),
 *  draft autosave, flush on hide, re-read on resume/remote rev. Sets appStore.status. */
export async function initPersistence(kv?: KVStore): Promise<void> {
  stopPersistence();
  const store = kv ?? (await openKV());
  const s: Session = {
    kv: store,
    injected: kv,
    lastSavedData: null,
    lastSavedDraft: null,
    retryDelay: RETRY_FIRST_MS,
    queue: Promise.resolve(),
    unsubs: [],
    corruptSnapshotSaved: false,
    real: null,
    markerAtLaunch: dataLivesInIndexedDB(),
    moved: false,
    adoptedCopiesLeft: false,
    wipeUnknown: false,
    // registerSW({ immediate: true }) checks at launch.
    lastUpdateCheck: currentDate().getTime(),
  };
  session = s;
  useAppStore.setState({ storageKind: store.kind });
  const profile = await readProfile(store);
  if (session !== s) return;
  await hydrate(s, profile);
  if (session !== s) return;
  startSubscriptions(s);
  registerServiceWorker(offerUpdate);
  // The request made when onboarding finished may have come from a browser tab that was refused. The
  // installed app asks again at every launch; persist() answers at once when it is already granted.
  const st = useAppStore.getState();
  if (st.status === 'ready' && st.profile === 'real' && st.data.progress.onboardingStep === 'done' && isStandalone()) {
    void requestPersist();
  }
  // After a load that worked only: nothing is written while recovery or read-only.
  if (useAppStore.getState().status === 'ready' && !s.wipeUnknown) await enqueue(s, () => deleteOldWipeCopies(s));
}

/** Never leaves the app on the loading line: a demo that cannot be built falls back to the real
 *  profile, and any other unexpected failure shows the recovery screen (whose "Bắt đầu lại" still
 *  snapshots the stored value before replacing it). */
async function hydrate(s: Session, profile: Profile): Promise<void> {
  // Before any load can adopt the localStorage document, and before any prewipe key is deleted.
  await honourOldWipe(s);
  if (session !== s) return;
  try {
    await loadProfile(s, profile);
    return;
  } catch {
    if (session !== s) return;
  }
  if (profile === 'demo') {
    try {
      await setStoredProfile(s.kv, 'real');
      await loadProfile(s, 'real');
      return;
    } catch {
      if (session !== s) return;
    }
  }
  enterRecovery('real', await storedRaw(s.kv, 'real'));
}

/** Stops autosave and every listener (tests, or before a re-init). Pending changes are not written. */
export function stopPersistence(): void {
  const s = session;
  if (!s) return;
  session = null;
  clearTimers(s);
  s.unsubs.forEach((u) => u());
  s.unsubs = [];
}

/** Write pending changes now. */
export async function flush(): Promise<void> {
  const s = session;
  if (!s) return;
  clearTimeout(s.dataTimer);
  clearTimeout(s.draftTimer);
  s.dataTimer = s.draftTimer = undefined;
  await enqueue(s, async () => {
    await writeData(s);
    await writeDraft(s);
  });
}

/** 'demo' builds makeDemoData(today) into nep:data:demo when absent; switching back loads nep:data:real.
 *  Leaving the demo discards it, so the next visit shows a demo dated for that day. Meanwhile the real
 *  document stays in memory (Session.real): an edit whose save was failing keeps retrying and comes
 *  back on return, instead of being dropped with the switch. */
export async function switchProfile(p: Profile): Promise<void> {
  const s = requireSession();
  assertWritable();
  const from = useAppStore.getState().profile;
  if (from === p) return;
  await flushWritable();
  if (from === 'real') {
    const st = useAppStore.getState();
    s.real = st.status === 'ready' ? { data: st.data, saved: st.data === s.lastSavedData } : null;
  }
  // Load first: if the demo cannot be built, the current profile stays as it was.
  try {
    await loadProfile(s, p);
  } catch (e) {
    if (from === 'real') s.real = null;
    throw e;
  }
  await setStoredProfile(s.kv, p);
  if (from === 'demo') await discardDemo(s.kv);
}

/** The real document as an import's snapshot must hold it (and a wipe counts its rev): the in-memory
 *  copy when loaded (it is the freshest), else what storage holds now. Throws when storage cannot be
 *  read. */
async function currentRealRaw(s: Session): Promise<string | undefined> {
  const st = useAppStore.getState();
  if (st.profile === 'real' && st.status === 'ready') return JSON.stringify(st.data);
  if (st.profile === 'demo' && s.real) return JSON.stringify(s.real.data);
  // From recovery this is read again rather than taken from corruptRaw: another tab may have replaced it.
  return storedRawOrThrow(s.kv, 'real');
}

/** Import: write a 'preimport' snapshot of the current document, then replace it.
 *  An import always lands in the real profile (a demo profile is left), with a rev above every
 *  copy other tabs may hold, so they adopt it: this tab's, the stored one (another tab may have
 *  saved a newer one) and, capped, the file's own, the only hint left when the stored value does not
 *  parse. The stale draft is dropped. Throws, and changes nothing, when the snapshot cannot be
 *  written. When the snapshot is stored but the new document is not, the import stays in memory
 *  with the save error and is retried like any save (writeAndAdopt). */
export async function replaceAll(data: AppData): Promise<void> {
  const s = requireSession();
  await flushWritable();
  await enqueue(s, async () => {
    const st = useAppStore.getState();
    const current = await currentRealRaw(s);
    if (current !== undefined) await snapshotOrThrow(s.kv, 'preimport', current);
    const baseRev = Math.max(
      revOf(current),
      revOf(await storedRaw(s.kv, 'real')),
      st.profile === 'real' ? st.data.rev : 0,
      s.real?.data.rev ?? 0,
      Math.min(data.rev, OUTSIDE_REV_CAP),
    );
    const next: AppData = { ...data, rev: baseRev + 1, updatedAt: currentDate().toISOString() };
    if (st.profile === 'demo') {
      await setStoredProfile(s.kv, 'real');
      await discardDemo(s.kv);
    }
    await s.kv.del(KEYS.draft('real')).catch(() => {});
    await writeAndAdopt(s, 'real', next);
  });
}

/** "Xóa toàn bộ": reset to emptyData, clear the drafts and the demo, then delete every snapshot and
 *  whatever a localStorage fallback left, since the dialog says everything on the device goes. No
 *  copy is kept: until the empty document is stored, the old one is still the stored one, and a
 *  failed write is retried like any save. Deleting is not a secure erase: the browser can keep the
 *  bytes on disk until it compacts its files. Throws, and changes nothing, when storage cannot be
 *  read for the rev. */
export async function wipeAll(): Promise<void> {
  const s = requireSession();
  await flushWritable();
  await enqueue(s, async () => {
    const st = useAppStore.getState();
    const current = await currentRealRaw(s);
    const baseRev = Math.max(
      revOf(current),
      revOf(await storedRaw(s.kv, 'real')),
      st.profile === 'real' ? st.data.rev : 0,
      s.real?.data.rev ?? 0,
    );
    const fresh: AppData = { ...emptyData(currentDate().toISOString()), rev: baseRev + 1 };
    await setStoredProfile(s.kv, 'real');
    await discardDemo(s.kv);
    await s.kv.del(KEYS.draft('real')).catch(() => {});
    // Whatever the write returns: a failed one is retried, and the user asked for the copies to go.
    await writeAndAdopt(s, 'real', fresh);
    await deleteSnapshots(s.kv);
    if (s.kv.kind !== 'localstorage') await clearLegacyLocal();
  });
}

const backupJson = (data: AppData, now: Date) => JSON.stringify(makeBackup(data, now.toISOString(), APP_VERSION), null, 2);

/** makeBackup + exportJsonFile('nep-sao-luu-YYYY-MM-DD.json') + markExported (unless cancelled).
 *  From the demo it backs up the real document (a demo file restored later would replace the real
 *  data) and marks nothing. Nothing is awaited before the share call: Safari drops the user
 *  activation across awaits. Throws when the real document is not loaded. */
export async function exportBackup(): Promise<'shared' | 'downloaded' | 'cancelled'> {
  const st = useAppStore.getState();
  const data = st.profile === 'real' ? st.data : session?.real?.data;
  if (!data) throw new Error('the real document is not loaded');
  const now = currentDate();
  const filename = `${vi.status.files.backup}-${toDateKey(now)}.json`;
  const result = await exportJsonFile(filename, backupJson(data, now));
  const after = useAppStore.getState();
  if (result !== 'cancelled' && st.profile === 'real' && after.profile === 'real' && after.status === 'ready') {
    apply(markExported, {});
  }
  return result;
}

/** Recovery screen (and the error boundary): save the user's data as a file. A document that
 *  decodes goes out as a backup, so "Khôi phục từ tệp" accepts it; only a value that does not decode
 *  is saved as it is. Returns false when there was nothing to save. */
export async function downloadRaw(): Promise<boolean> {
  const st = useAppStore.getState();
  const now = currentDate();
  // The in-memory document is the freshest copy when ready; reading storage would cost the
  // user activation that Web Share needs. In the demo, the user's data is the real document.
  const loaded = st.status === 'ready' ? (st.profile === 'real' ? st.data : session?.real?.data) : undefined;
  let body = loaded ? backupJson(loaded, now) : undefined;
  if (body === undefined) {
    let raw = st.corruptRaw;
    if (raw === undefined && session) raw = await storedRaw(session.kv, st.status === 'ready' ? 'real' : st.profile);
    if (raw === undefined) return false;
    const decoded = decode(raw);
    body = decoded.kind === 'ok' ? backupJson(decoded.data, now) : raw;
  }
  const filename = `${vi.status.files.raw}-${toDateKey(now)}.json`;
  return (await exportJsonFile(filename, body)) !== 'cancelled';
}

/** Recovery screen "Bắt đầu lại": keep the 'corrupt' snapshot, start from emptyData.
 *  Storage is read again first, and a value that now decodes (a read error that passed, or another
 *  tab that restored or started over) is adopted instead of replaced. Throws, leaving storage as
 *  it was, when the stored value cannot be read or its snapshot cannot be written. */
export async function startFresh(): Promise<void> {
  const s = requireSession();
  const { status, profile, corruptRaw } = useAppStore.getState();
  if (status !== 'recovery') return;
  const raw = await storedRawOrThrow(s.kv, profile);
  if (session !== s) return;
  if (raw !== undefined && decode(raw).kind !== 'corrupt') {
    await loadProfile(s, profile);
    return;
  }
  // The launch already kept this exact value; any other value (another tab's) gets its own copy.
  if (raw !== undefined && !(s.corruptSnapshotSaved && raw === corruptRaw)) {
    await snapshotOrThrow(s.kv, 'corrupt', raw);
  }
  const fresh: AppData = { ...emptyData(currentDate().toISOString()), rev: revOf(raw) + 1 };
  let replaced = false;
  await enqueue(s, async () => {
    // Checked again right before the write: another tab may have stored something since.
    if ((await storedRawOrThrow(s.kv, profile)) !== raw) return;
    await s.kv.del(KEYS.draft(profile)).catch(() => {});
    await writeAndAdopt(s, profile, fresh);
    replaced = true;
  });
  if (!replaced && session === s && useAppStore.getState().status === 'recovery') await loadProfile(s, profile);
}

/** Recovery screen "Thử lại" (offered when storage could not be read): opens storage again and
 *  reloads, so an IndexedDB that failed to open at launch gets another chance. */
export async function retryLoad(): Promise<void> {
  const s = requireSession();
  if (useAppStore.getState().status !== 'recovery') return;
  await initPersistence(s.injected);
}

/** Newest snapshot timestamp per reason, for diagnostics and tests. */
export async function listSnapshots(): Promise<{ reason: string; at: ISODateTime }[]> {
  const s = session;
  if (!s) return [];
  const newest = new Map<string, ISODateTime>();
  for (const key of await s.kv.keys(KEYS.backups)) {
    const rest = key.slice(KEYS.backups.length);
    const sep = rest.indexOf(':');
    if (sep <= 0) continue;
    const reason = rest.slice(0, sep);
    const at = rest.slice(sep + 1);
    const seen = newest.get(reason);
    if (seen === undefined || at > seen) newest.set(reason, at);
  }
  return [...newest].map(([reason, at]) => ({ reason, at })).sort((a, b) => a.reason.localeCompare(b.reason));
}
