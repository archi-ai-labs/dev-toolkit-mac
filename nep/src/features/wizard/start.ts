import { useCallback } from 'react';
import { useLocation } from 'wouter';
import { depthNow, navState, paths, useNav, type Nav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { cleanLaws, validateStep, visibleSteps, type DraftInit } from '../../domain/draft';
import type { AppData, HabitDraft, Id } from '../../domain/types';
import { currentCtx, useAppStore } from '../../store/appStore';
import { clearDraft, createDraftOf, startDraft, startReanchorDraft, useDraftStore } from '../../store/draftStore';
import { askConfirm, showToast } from '../../store/uiStore';

/** The day has at least one entry besides the two bookends, so a new habit has somewhere to go. */
export function hasListedDay(data: AppData): boolean {
  return Object.values(data.entries).some((e) => !e.archivedAt && !e.role);
}

// Wizard history: every step entry carries `wizardBase`, the history depth the wizard was opened
// from. Leaving it (Đóng, Bắt đầu, the end of a re-anchor) pops back to that depth in one move, so no
// step is left behind to reopen with the back button. A step reached by a deep link has none.

/** The current entry's `wizardBase`, or undefined when the wizard was opened by a deep link. */
export function wizardBase(): number | undefined {
  const base = navState().wizardBase;
  return typeof base === 'number' && Number.isInteger(base) && base >= 0 ? base : undefined;
}

/** Leaves the wizard in one move: history pops back to where it was opened, taking every step with it,
 *  then `land` runs. A deep-linked step just lands. */
export function leaveWizard(unwind: Nav['unwind'], land: () => void): void {
  const base = wizardBase();
  if (base === undefined) land();
  else unwind(base, land);
}

/** The sheet path a re-anchor returns to: the habit sheet or the page of it that opened the wizard. */
export function reanchorSheet(): string | undefined {
  const sheet = navState().reanchorSheet;
  return typeof sheet === 'string' ? sheet : undefined;
}

/** History state for another step of the same wizard. */
export const wizardState = (base: number | undefined): Record<string, unknown> | undefined =>
  base === undefined ? undefined : { wizardBase: base };

/** SPEC §3 guards on the way in: a day with only the bookends goes to /edit-day with a toast, ratings
 *  neither finished nor deferred go to /edit-day/rate. False when it navigated there instead. */
function mayOpen(data: AppData, go: Nav['go']): boolean {
  if (!hasListedDay(data)) {
    showToast({ text: vi.wizard.emptyDay, tone: 'info' });
    go(paths.editDay);
    return false;
  }
  if (!data.progress.ratedAt) {
    go(paths.editDayRate);
    return false;
  }
  return true;
}

/** Something the user wrote into the draft, not only what the wizard prefilled (anchor, identity,
 *  schedule, place): dropping such a draft loses work, so it is never replaced without asking. */
export function draftHasContent(draft: HabitDraft): boolean {
  const typed = (s: string | undefined) => !!s?.trim();
  const who = draft.identity;
  return (
    typed(draft.behavior) ||
    typed(draft.twoMinute) ||
    (!!who && 'statement' in who && typed(who.statement)) ||
    Object.keys(cleanLaws(draft.laws)).length > 0
  );
}

/** "Làm tiếp" on the draft-resume block: reopens the saved create draft at its first incomplete
 *  step, pushing every earlier visible step first (all carrying the same `wizardBase`), so "Quay lại"
 *  and browser back walk the steps in order. Owned by the wizard; called by TodayScreen. */
export function useResumeDraft(): () => void {
  const { go } = useNav();
  return useCallback(() => {
    // A re-anchor session still holding the slot (the app closed mid-way) gives it back first.
    if (useDraftStore.getState().draft?.mode === 'reanchor') clearDraft();
    const draft = useDraftStore.getState().draft;
    const data = useAppStore.getState().data;
    if (!draft || !mayOpen(data, go)) return;
    const steps = visibleSteps(draft, data);
    const { today } = currentCtx();
    // Every step before the first incomplete one is complete, so none of them redirects.
    const stop = steps.findIndex((s) => validateStep(s, draft, data, today).missing !== undefined);
    const shown = stop === -1 ? steps : steps.slice(0, stop + 1);
    const state = { wizardBase: depthNow() };
    if (shown.length === 0) go(paths.wizard('behavior'), { state });
    for (const step of shown) go(paths.wizard(step), { state });
  }, [go]);
}

/** Entry point to the wizard from anywhere (entry sheet, O5, home, Bản thân).
 *  Guards: scorecard with only bookends -> toast "Kể lại ngày của bạn trước, để thói quen mới có chỗ gắn vào."
 *  and go to /edit-day; ratings neither finished nor deferred -> /edit-day/rate. A create draft the user
 *  has written into is not replaced silently: a dialog offers to continue it or to start over.
 *  Otherwise startDraft(init) and go to the first visible step. */
export function useStartHabit(): (init: DraftInit) => void {
  const { go } = useNav();
  const resume = useResumeDraft();
  return useCallback(
    (init: DraftInit) => {
      if (!mayOpen(useAppStore.getState().data, go)) return;
      const open = () => {
        const draft = startDraft(init);
        const first = visibleSteps(draft, useAppStore.getState().data)[0] ?? 'behavior';
        go(paths.wizard(first), { state: { wizardBase: depthNow() } });
      };
      const pending = createDraftOf(useDraftStore.getState());
      if (!pending || !draftHasContent(pending)) {
        open();
        return;
      }
      const c = vi.wizard.pendingDraft;
      askConfirm({
        title: c.title(pending.twoMinute?.trim() || pending.behavior?.trim() || c.fallback),
        body: c.body,
        actions: [
          { label: c.resume, onClick: resume, variant: 'primary' },
          { label: c.startOver, onClick: open, variant: 'secondary' },
        ],
      });
    },
    [go, resume],
  );
}

/** "Đổi việc gắn vào": startReanchorDraft(habitId) and go to /new/anchor. A create draft in progress
 *  waits in the draft store's stash and comes back when the re-anchor draft is cleared. */
export function useStartReanchor(): (habitId: Id) => void {
  const { go } = useNav();
  const [location] = useLocation();
  return useCallback(
    (habitId: Id) => {
      startReanchorDraft(habitId);
      // Leaving the re-anchor step always lands on the habit sheet, on the page it was opened from
      // (`reanchorSheet`). Opened from the timeline's amber block, the sheet is pushed first so that
      // entry exists and is the wizard's base.
      const main = paths.habit(habitId);
      const onSheet = location === main || location.startsWith(`${main}/`);
      if (!onSheet) go(main);
      go(paths.wizard('anchor'), { state: { wizardBase: depthNow(), reanchorSheet: onSheet ? location : main } });
    },
    [go, location],
  );
}
