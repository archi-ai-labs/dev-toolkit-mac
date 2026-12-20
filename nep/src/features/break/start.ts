import { useCallback } from 'react';
import { depthNow, paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { breakDraftHasContent, BREAK_STEPS, validateBreakStep } from '../../domain/breakDraft';
import { canStartPlan, replacementAnchor } from '../../domain/breakPlan';
import type { DraftInit } from '../../domain/draft';
import type { BreakDraft, Id } from '../../domain/types';
import { useAppStore } from '../../store/appStore';
import { clearBreakDraft, startBreakDraft, useBreakDraftStore } from '../../store/breakDraftStore';
import { askConfirm } from '../../store/uiStore';
import { useStartHabit } from '../wizard/start';

/** Steps to push when a draft is reopened: every step up to the first one that still misses
 *  something, so "Quay lại" and browser back walk them in order. */
function resumeSteps(draft: BreakDraft) {
  const stop = BREAK_STEPS.findIndex((s) => validateBreakStep(s, draft).missing !== undefined);
  return stop === -1 ? BREAK_STEPS : BREAK_STEPS.slice(0, stop + 1);
}

/** "Bớt việc này": SPEC §13.2 History. Reuses an in-memory draft for the same entry; asks
 *  "Bỏ kế hoạch đang làm dở?" before replacing a draft with content for another entry that still
 *  exists and has no live plan; pushes /break/new/:entryId/cue with state { wizardBase: depthNow() }. */
export function useStartBreak(): (entryId: Id) => void {
  const { go } = useNav();
  return useCallback(
    (entryId: Id) => {
      const can = canStartPlan(useAppStore.getState().data, entryId);
      if (!can.ok) {
        // A live plan opened from a stale screen goes to that plan; other refusals offer no start.
        if (can.reason === 'hasPlan' && can.planId) go(paths.breakPlan(can.planId));
        return;
      }
      const open = () => {
        startBreakDraft(entryId);
        go(paths.breakNew(entryId, 'cue'), { state: { wizardBase: depthNow() } });
      };
      const other = useBreakDraftStore.getState().draft;
      if (!other || other.entryId === entryId) {
        open();
        return;
      }
      // A draft whose entry is gone, archived, or given a plan in another tab cannot be finished: "Làm
      // tiếp" would only bounce off the wizard's guard, so it goes like an empty one. An entry only
      // re-rated still asks: "Làm tiếp" lands on its sheet, where − and "Bớt việc này" reopen this draft.
      const still = canStartPlan(useAppStore.getState().data, other.entryId);
      if (!breakDraftHasContent(other) || (!still.ok && still.reason !== 'notMinus')) {
        clearBreakDraft();
        open();
        return;
      }
      const resume = () => {
        // The draft's entry may have changed since (another tab): the wizard's guard sorts it out.
        const state = { wizardBase: depthNow() };
        for (const step of resumeSteps(other)) go(paths.breakNew(other.entryId, step), { state });
      };
      const t = vi.breakPlan;
      askConfirm({
        title: t.closeTitle,
        body: t.closeBody,
        actions: [
          {
            label: t.closeConfirm,
            variant: 'primary',
            onClick: () => {
              clearBreakDraft();
              open();
            },
          },
          { label: t.closeKeep, variant: 'secondary', onClick: resume },
        ],
      });
    },
    [go],
  );
}

/** "Thêm thói quen thay thế": SPEC §13.4 replacement hand-off. Starts the habit wizard with
 *  { anchor: replacementAnchor(plan), identity: plan's identity, breakPlanId } through the existing
 *  useStartHabit flow (its guards and draft confirm apply). */
export function useStartReplacement(): (planId: Id) => void {
  const startHabit = useStartHabit();
  return useCallback(
    (planId: Id) => {
      const data = useAppStore.getState().data;
      const plan = data.breakPlans[planId];
      if (!plan) return;
      // An identity archived since the plan started is not preselected: the wizard asks instead.
      const identity = plan.identityId ? data.identities[plan.identityId] : undefined;
      // A variable, not a literal: DraftInit gains breakPlanId in domain/draft.ts (SPEC §13.3).
      const init: DraftInit & { breakPlanId?: Id } = {
        anchor: replacementAnchor(data, plan),
        identity: identity && !identity.archivedAt ? { existingId: identity.id } : undefined,
        breakPlanId: plan.id,
      };
      startHabit(init);
    },
    [startHabit],
  );
}
