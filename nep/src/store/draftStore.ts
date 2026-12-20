import { create } from 'zustand';
import { draftForReanchor, newDraft, type DraftInit } from '../domain/draft';
import type { FourLaws, HabitDraft, Id } from '../domain/types';
import { currentCtx, useAppStore } from './appStore';

// The add-habit wizard draft. Persisted under nep:draft by store/persistence.ts; never exported.
// A re-anchor session borrows the `draft` slot; the create draft it displaces waits in `stash`
// and comes back when the re-anchor draft is cleared, so "Bạn đang thêm dở" is never lost.

interface DraftState {
  draft: HabitDraft | null;
  /** The create draft set aside while a re-anchor draft is active. */
  stash: HabitDraft | null;
}

export const useDraftStore = create<DraftState>(() => ({ draft: null, stash: null }));

/** The create draft, whether it is active or stashed behind a re-anchor session. This is what
 *  persistence writes to nep:draft and what the "Bạn đang thêm dở" block shows. */
export function createDraftOf(s: DraftState): HabitDraft | null {
  return s.draft?.mode === 'reanchor' ? s.stash : s.draft;
}

export function startDraft(init: DraftInit): HabitDraft {
  const ctx = currentCtx();
  const draft = newDraft(useAppStore.getState().data, init, ctx.now);
  useDraftStore.setState({ draft, stash: null });
  return draft;
}

export function startReanchorDraft(habitId: Id): HabitDraft {
  const ctx = currentCtx();
  const draft = draftForReanchor(useAppStore.getState().data, habitId, ctx.today, ctx.now);
  const cur = useDraftStore.getState();
  useDraftStore.setState({ draft, stash: createDraftOf(cur) });
  return draft;
}

export function patchDraft(patch: Partial<HabitDraft>): void {
  const draft = useDraftStore.getState().draft;
  if (draft) useDraftStore.setState({ draft: { ...draft, ...patch } });
}

/** Keys present with value undefined remove that lever. */
export function patchDraftLaws(patch: Partial<FourLaws>): void {
  const draft = useDraftStore.getState().draft;
  if (!draft) return;
  const laws: FourLaws = { ...draft.laws, ...patch };
  for (const k of Object.keys(patch) as (keyof FourLaws)[]) if (patch[k] === undefined) delete laws[k];
  useDraftStore.setState({ draft: { ...draft, laws } });
}

export function dismissWarning(code: string): void {
  const draft = useDraftStore.getState().draft;
  if (draft && !draft.dismissed.includes(code)) {
    useDraftStore.setState({ draft: { ...draft, dismissed: [...draft.dismissed, code] } });
  }
}

/** Clears the active draft. Clearing a re-anchor draft brings the stashed create draft back. */
export function clearDraft(): void {
  const { draft, stash } = useDraftStore.getState();
  useDraftStore.setState(draft?.mode === 'reanchor' ? { draft: stash, stash: null } : { draft: null, stash: null });
}
