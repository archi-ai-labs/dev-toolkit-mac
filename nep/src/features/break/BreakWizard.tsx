import { useEffect, useRef, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { createBreakPlan } from '../../domain/breakCommands';
import { BREAK_STEPS, breakDraftHasContent } from '../../domain/breakDraft';
import { isDomainError } from '../../domain/errors';
import { own } from '../../domain/records';
import { sortedEntries } from '../../domain/scorecard';
import type { AppData, BreakDraft, ScorecardEntry } from '../../domain/types';
import { currentHash } from '../../platform/device';
import { newId } from '../../platform/ids';
import { apply, useAppStore } from '../../store/appStore';
import { clearBreakDraft, useBreakDraftStore } from '../../store/breakDraftStore';
import { useData } from '../../store/selectors';
import { askConfirm, setPlanStarted, showToast } from '../../store/uiStore';
import { StepHeader } from '../../ui/Layout';
import { wizardBase, wizardState } from '../wizard/start';
import { isBreakStep, parseStatement, validCueId, wizardGuard } from './guards';
import { StepCue } from './StepCue';
import { StepLevers } from './StepLevers';
import { StepPlanReview } from './StepPlanReview';

/** What the frame hands every step. `next` is the following step, or the commit on the last one. */
export interface BreakStepFrame {
  draft: BreakDraft;
  data: AppData;
  entry: ScorecardEntry;
  header: ReactNode;
  next: () => void;
  back: () => void;
}

/** The route as wouter sees it ('/break/new/e2/cue'). */
const routeNow = (): string => '/' + currentHash().replace(/^#?\/?/, '');

/** What the commit may be refused for when the day changed under the draft: a cue entry archived or
 *  moved below, an identity archived. Those fall back as the screens already show them. */
function readyToCommit(data: AppData, draft: BreakDraft): BreakDraft {
  const identity = draft.identityId ? data.identities[draft.identityId] : undefined;
  // A whole sentence typed in the field says its own kind ("Tôi là người …"); the segment is the default.
  const statement = parseStatement(draft.statementText ?? '');
  const next: BreakDraft = {
    ...draft,
    precedingEntryId: validCueId(sortedEntries(data.entries), draft.entryId, draft.precedingEntryId),
    identityId: identity && !identity.archivedAt ? identity.id : undefined,
    statementKind: (statement.text && statement.kind) || draft.statementKind,
    statementText: statement.text || undefined,
  };
  for (const k of ['precedingEntryId', 'identityId', 'statementText'] as const) if (next[k] === undefined) delete next[k];
  return next;
}

/** BW plan wizard (#/break/new/:entryId/:step), full screen, with the mount-time guards. SPEC §13.2, §13.4 BW. */
export function BreakWizard(props: { entryId: string; step: string }) {
  const { entryId, step } = props;
  const draft = useBreakDraftStore((st) => st.draft);
  const data = useData();
  const { go, back, unwind } = useNav();
  // Set on every way out, so a guard cannot redirect mid-action and a second tap does nothing.
  const leaving = useRef(false);

  const guard = wizardGuard(data, draft, entryId, step);
  const guardKind = guard?.kind;
  const guardTo = guard?.kind === 'replace' ? guard.to : undefined;
  const guardWithin = guard?.kind === 'replace' && guard.withinWizard === true;
  useEffect(() => {
    if (leaving.current || guardKind === undefined) return;
    if (guardKind === 'replace') {
      if (guardTo) go(guardTo, { replace: true, state: guardWithin ? wizardState(wizardBase()) : undefined });
      return;
    }
    // No draft for this entry (a reload drops it): back to where the wizard was opened, and on to the
    // entry sheet when that was somewhere else (B0). A deep link just becomes the entry sheet.
    leaving.current = true;
    const sheet = paths.entry(entryId);
    const base = wizardBase();
    if (base === undefined) {
      go(sheet, { replace: true });
      return;
    }
    unwind(base, () => {
      if (routeNow() !== sheet) go(sheet);
    });
  }, [guardKind, guardTo, guardWithin, entryId, go, unwind]);

  const entry = own(data.entries, entryId);
  if (guard || !draft || !entry || !isBreakStep(step)) return null;

  const index = BREAK_STEPS.indexOf(step);

  /** Leaves the wizard in one move: history pops back to where it was opened, taking every step with
   *  it, then `land` runs. A deep-linked step just lands. */
  const leave = (land: () => void) => {
    leaving.current = true;
    const base = wizardBase();
    if (base === undefined) land();
    else unwind(base, land);
  };

  const onBack = () => {
    const prev = BREAK_STEPS[index - 1];
    back(prev ? paths.breakNew(entryId, prev) : paths.entry(entryId));
  };

  /** SPEC §13.2: Đóng drops the draft, after asking when something was typed or chosen. */
  const onClose = () => {
    if (leaving.current) return;
    const exit = () => {
      if (leaving.current) return;
      clearBreakDraft();
      if (wizardBase() === undefined) {
        leaving.current = true;
        go(paths.entry(entryId), { replace: true });
        return;
      }
      leave(() => {});
    };
    const latest = useBreakDraftStore.getState().draft;
    if (!latest || !breakDraftHasContent(latest)) {
      exit();
      return;
    }
    const t = vi.breakPlan;
    askConfirm({
      title: t.closeTitle,
      body: t.closeBody,
      actions: [
        { label: t.closeConfirm, variant: 'primary', onClick: exit },
        { label: t.closeKeep, variant: 'secondary', onClick: () => {} },
      ],
    });
  };

  /** Bắt đầu bớt: commit once, drop the draft, unwind, land on Ngày with the row in view. */
  const commit = () => {
    if (leaving.current) return;
    leaving.current = true;
    const latest = useBreakDraftStore.getState().draft ?? draft;
    try {
      apply(createBreakPlan, { draft: readyToCommit(useAppStore.getState().data, latest), id: newId() });
    } catch (e) {
      leaving.current = false;
      if (isDomainError(e)) {
        showToast({ text: vi.breakPlan.review.failed, tone: 'error' });
        return;
      }
      throw e;
    }
    clearBreakDraft();
    leave(() => {
      setPlanStarted(entryId);
      go(paths.today, { replace: true });
      showToast({ text: vi.breakPlan.review.started(entry.label) });
    });
  };

  const next = () => {
    if (leaving.current) return;
    const following = BREAK_STEPS[index + 1];
    if (following) go(paths.breakNew(entryId, following), { state: wizardState(wizardBase()) });
    else commit();
  };

  const frame: BreakStepFrame = {
    draft,
    data,
    entry,
    next,
    back: onBack,
    header: (
      <StepHeader
        step={index + 1}
        total={BREAK_STEPS.length}
        onBack={onBack}
        right={{ label: vi.common.close, onClick: onClose }}
      />
    ),
  };

  switch (step) {
    case 'cue':
      return <StepCue frame={frame} />;
    case 'levers':
      return <StepLevers frame={frame} />;
    case 'review':
      return <StepPlanReview frame={frame} />;
  }
}
