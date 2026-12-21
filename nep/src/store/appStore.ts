import { create } from 'zustand';
import { emptyData } from '../domain/empty';
import { DomainError } from '../domain/errors';
import type { AppData, Command, Ctx } from '../domain/types';
import type { KVStore } from '../platform/kv';
import { makeCtx } from '../platform/clock';
import { dropUndoActions } from './uiStore';

// One AppData document in memory. Features never mutate it: they call apply(command, input).
// store/persistence.ts hydrates this store and saves `data` whenever it changes.

export type AppStatus = 'loading' | 'ready' | 'readOnly' | 'recovery';
export type Profile = 'real' | 'demo';
export type SaveState = 'idle' | 'saving' | 'error';

export interface AppState {
  status: AppStatus;
  profile: Profile;
  data: AppData;
  saveState: SaveState;
  storageKind: KVStore['kind'];
  /** One level, for the toast "Hoàn tác": the document before the labelled action. */
  undo: { label: string; data: AppData } | null;
  /** Raw stored value that failed to load (status 'recovery'). */
  corruptRaw?: string;
}

export const useAppStore = create<AppState>(() => ({
  status: 'loading',
  profile: 'real',
  data: emptyData(new Date(0).toISOString()),
  saveState: 'idle',
  storageKind: 'memory',
  undo: null,
}));

// Whenever the undo snapshot goes (an unlabelled change made it unsafe to restore, another tab's
// newer document was adopted, a profile switch or an import, or the undo itself ran), a toast's
// "Hoàn tác" goes with it, so it is never left on screen doing nothing.
useAppStore.subscribe((st, prev) => {
  if (prev.undo && !st.undo) dropUndoActions();
});

export function currentCtx(): Ctx {
  return makeCtx(useAppStore.getState().data.settings.dayStartMin);
}

export interface ApplyOptions {
  /** Takes a new undo snapshot under this label (the toast's "Hoàn tác"). */
  undoLabel?: string;
  /** v1.2 (SPEC §14.6 Undo): keeps the current snapshot and label untouched when undo?.label equals
   *  this, so the feel choices on a check-off toast leave its "Hoàn tác" restoring the state before the
   *  check-off. Otherwise it behaves as an unlabelled apply. `undoLabel` wins when both are given. */
  extendUndo?: string;
  /** For a change that stands on its own, whatever the snapshot undoes (R1's dismissal of the Ngày
   *  offer, SPEC §14.2): the command also runs on the current snapshot, which keeps its label, so a
   *  later "Hoàn tác" restores everything but this change. `undoLabel` wins when both are given. */
  keepOnUndo?: boolean;
}

function nextUndo(s: AppState, opts: ApplyOptions | undefined, also: (d: AppData) => AppData): AppState['undo'] {
  if (opts?.undoLabel) return { label: opts.undoLabel, data: s.data };
  if (opts?.keepOnUndo && s.undo) return { label: s.undo.label, data: also(s.undo.data) };
  // The label names the action the snapshot undoes: a change made under another label, or after the
  // snapshot already went, must not ride on it.
  if (opts?.extendUndo !== undefined && s.undo?.label === opts.extendUndo) return s.undo;
  return null;
}

/** Runs a pure command against the current document and commits the result.
 *  Throws DomainError (from the command, or INVALID_INPUT while read-only). */
export function apply<I>(cmd: Command<I>, input: I, opts?: ApplyOptions): AppData {
  const s = useAppStore.getState();
  if (s.status === 'readOnly') throw new DomainError('INVALID_INPUT', 'readOnly');
  const ctx = makeCtx(s.data.settings.dayStartMin);
  const next = cmd(s.data, input, ctx);
  if (next === s.data) return next;
  const stamped: AppData = { ...next, rev: s.data.rev + 1, updatedAt: ctx.now };
  // An unlabelled change after a labelled one makes the old snapshot unsafe to restore: it is
  // dropped (and with it the toast's "Hoàn tác", see the subscription above). An extended one
  // keeps it, and restoring it also undoes this change; a kept one is made on it too.
  useAppStore.setState({ data: stamped, undo: nextUndo(s, opts, (d) => cmd(d, input, ctx)) });
  return stamped;
}

/** Restores the snapshot taken before the last labelled action. Returns false when there is none. */
export function revertUndo(): boolean {
  const s = useAppStore.getState();
  if (!s.undo || s.status === 'readOnly') return false;
  const ctx = makeCtx(s.data.settings.dayStartMin);
  useAppStore.setState({ data: { ...s.undo.data, rev: s.data.rev + 1, updatedAt: ctx.now }, undo: null });
  return true;
}
