import { useEffect, useRef } from 'react';
import { basePath, paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { createHabitFromDraft } from '../../domain/commands';
import { visibleSteps } from '../../domain/draft';
import { isDomainError } from '../../domain/errors';
import { newId } from '../../platform/ids';
import { apply } from '../../store/appStore';
import { clearDraft, patchDraft, useDraftStore } from '../../store/draftStore';
import { useData, useToday } from '../../store/selectors';
import { setInsertion, showToast } from '../../store/uiStore';
import { StepHeader } from '../../ui/Layout';
import { applyReanchorDraft } from './commit';
import { isWizardStep, wizardRedirect } from './guards';
import type { StepFrame } from './parts';
import { reanchorSheet, wizardBase, wizardState } from './start';
import { StepAnchor } from './StepAnchor';
import { StepBehavior } from './StepBehavior';
import { StepIdentity } from './StepIdentity';
import { StepReview } from './StepReview';
import { StepTiny } from './StepTiny';

/** A commit refused because of the chosen anchor (eligibility, a cycle, or the anchor itself gone). */
const isAnchorError = (e: unknown): boolean =>
  isDomainError(e, 'ANCHOR_NOT_ELIGIBLE') ||
  isDomainError(e, 'ANCHOR_CYCLE') ||
  (isDomainError(e, 'NOT_FOUND') && typeof e.detail === 'object' && e.detail !== null && 'anchor' in e.detail);

/** W Wizard frame + steps (#/new/:step). Guards per SPEC §3 route table. SPEC §4 W. */
export function Wizard(props: { step: string }) {
  const draft = useDraftStore((st) => st.draft);
  const data = useData();
  const { today, nowMin } = useToday();
  const { go, back, unwind } = useNav();
  // Set on the way out, so the guard does not redirect and a second tap does not leave twice.
  const leaving = useRef(false);
  useCancelReanchorOnLeave();

  const redirect = wizardRedirect(draft, data, props.step);
  const redirectTo = redirect?.to;
  const redirectToast = redirect?.toast;
  const redirectClear = redirect?.clear;
  const redirectWithin = redirect?.withinWizard;
  useEffect(() => {
    if (leaving.current || redirectTo === undefined) return;
    if (redirectClear) clearDraft();
    if (redirectToast) showToast({ text: redirectToast, tone: 'info' });
    go(redirectTo, { replace: true, state: redirectWithin ? wizardState(wizardBase()) : undefined });
  }, [redirectTo, redirectToast, redirectClear, redirectWithin, go]);

  if (!draft || redirect || !isWizardStep(props.step)) return null;

  const step = props.step;
  const steps = visibleSteps(draft, data);
  const index = steps.indexOf(step);
  const reanchor = draft.mode === 'reanchor';
  const habitId = draft.reanchorHabitId;

  /** Leaves the wizard in one move: history pops back to where the wizard was opened, taking every
   *  step with it, then `land` makes the final navigation. A deep-linked step just lands. */
  const leave = (land: () => void) => {
    leaving.current = true;
    const base = wizardBase();
    if (base === undefined) land();
    else unwind(base, land);
  };

  /** Re-anchoring is one screen over the habit sheet: every way out drops its draft (a create draft
   *  it set aside comes back) and lands on the sheet. */
  const exitReanchor = () => {
    if (leaving.current) return;
    const sheet = reanchorSheet() ?? (habitId ? paths.habit(habitId) : basePath());
    if (wizardBase() === undefined) {
      leaving.current = true;
      clearDraft();
      back(sheet);
      return;
    }
    // The sheet's own entry is replaced by itself, so the route changes in the same render as the
    // draft: this step never shows the create draft that clearDraft brings back.
    leave(() => {
      go(sheet, { replace: true });
      clearDraft();
    });
  };

  const onBack = reanchor
    ? exitReanchor
    : () => {
        const prev = steps[index - 1];
        back(prev ? paths.wizard(prev) : basePath());
      };

  /** SPEC W: Đóng goes to Ngày and keeps the draft. */
  const onClose = reanchor
    ? exitReanchor
    : () => {
        if (leaving.current) return;
        leave(() => {
          go(basePath(), { replace: true });
          showToast({ text: vi.wizard.closed });
        });
      };

  /** The data changed under a chosen anchor (another tab, a day rollover): ask for another one. */
  const anchorGone = (e: unknown): boolean => {
    if (!isAnchorError(e)) return false;
    showToast({ text: vi.wizard.anchor.unavailableAnymore, tone: 'error' });
    patchDraft({ anchor: undefined, anchorRushed: undefined });
    if (step !== 'anchor') go(paths.wizard('anchor'), { state: wizardState(wizardBase()) });
    return true;
  };

  /** Any other refusal is said out loud and the draft stays; it is never a silent dead button. */
  const refused = (e: unknown): boolean => {
    if (anchorGone(e)) return true;
    if (!isDomainError(e)) return false;
    showToast({ text: reanchor ? vi.wizard.reanchorFailed : vi.wizard.commitFailed, tone: 'error' });
    return true;
  };

  const commit = () => {
    if (leaving.current) return;
    // The store, not this render: a warning dismissed in the same tap is already in it.
    // A prep attached to an entry deleted while the draft waited becomes a one-time task (draftToHabit).
    const latest = useDraftStore.getState().draft ?? draft;
    if (latest.mode === 'reanchor') {
      try {
        apply(applyReanchorDraft, { draft: latest });
      } catch (e) {
        if (refused(e)) return;
        throw e;
      }
      exitReanchor();
      return;
    }
    const id = newId();
    try {
      apply(createHabitFromDraft, { draft: latest, id });
    } catch (e) {
      if (refused(e)) return;
      throw e;
    }
    // The habit exists now, so the draft goes at once: closing the app mid-way must not leave it
    // to be committed a second time.
    leaving.current = true;
    clearDraft();
    leave(() => {
      setInsertion(id);
      go(basePath(), { replace: true });
    });
  };

  const next = () => {
    const following = steps[index + 1];
    if (!reanchor && following) go(paths.wizard(following), { state: wizardState(wizardBase()) });
    else commit();
  };

  const frame: StepFrame = {
    draft,
    data,
    today,
    nowMin,
    next,
    back: onBack,
    header: (
      <StepHeader
        step={reanchor ? undefined : index + 1}
        total={reanchor ? undefined : steps.length}
        onBack={onBack}
        right={{ label: vi.common.close, onClick: onClose }}
      />
    ),
  };

  switch (step) {
    case 'identity':
      return <StepIdentity frame={frame} />;
    case 'behavior':
      return <StepBehavior frame={frame} />;
    case 'tiny':
      return <StepTiny frame={frame} />;
    case 'anchor':
      return <StepAnchor frame={frame} />;
    case 'review':
      return <StepReview frame={frame} />;
  }
}

let mountedWizards = 0;

/** Browser or Android back out of the re-anchor step leaves no draft behind (a create draft stays,
 *  by design). The check waits a tick: StrictMode's mount, unmount, mount must not count as leaving,
 *  and only the draft that was open on the way out is dropped. */
function useCancelReanchorOnLeave() {
  useEffect(() => {
    mountedWizards += 1;
    return () => {
      mountedWizards -= 1;
      const open = useDraftStore.getState().draft;
      if (open?.mode !== 'reanchor') return;
      setTimeout(() => {
        if (mountedWizards === 0 && useDraftStore.getState().draft === open) clearDraft();
      }, 0);
    };
  }, []);
}
