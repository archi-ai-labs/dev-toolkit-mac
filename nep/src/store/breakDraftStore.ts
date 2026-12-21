import { create } from 'zustand';
import { newBreakDraft } from '../domain/breakDraft';
import type { BreakDraft, Id } from '../domain/types';
import { currentCtx, useAppStore } from './appStore';

// The break-plan wizard draft (SPEC §13.2, §13.3). In memory only: never persisted or exported. A reload
// drops it, and the wizard's guard sends the user back to where the wizard was opened.

interface BreakDraftState {
  draft: BreakDraft | null;
}

export const useBreakDraftStore = create<BreakDraftState>(() => ({ draft: null }));

/** Reuses the current draft when it is for the same entry; otherwise starts a fresh one. */
export function startBreakDraft(entryId: Id): BreakDraft {
  const cur = useBreakDraftStore.getState().draft;
  if (cur?.entryId === entryId) return cur;
  const draft = newBreakDraft(useAppStore.getState().data, entryId, currentCtx().now);
  useBreakDraftStore.setState({ draft });
  return draft;
}

/** Keys present with value undefined clear that field. */
export function patchBreakDraft(patch: Partial<BreakDraft>): void {
  const cur = useBreakDraftStore.getState().draft;
  if (!cur) return;
  const next: BreakDraft = { ...cur, ...patch };
  for (const k of Object.keys(patch) as (keyof BreakDraft)[]) if (patch[k] === undefined) delete next[k];
  useBreakDraftStore.setState({ draft: next });
}

export function clearBreakDraft(): void {
  useBreakDraftStore.setState({ draft: null });
}
