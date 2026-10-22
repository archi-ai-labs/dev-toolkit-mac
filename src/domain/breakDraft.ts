import { precedingEntry } from './breakPlan';
import type { AppData, BreakDraft, BreakStep, Id, ISODateTime } from './types';

// The 3-step break-plan wizard's pure logic. SPEC §13.6 "Plan draft".

export const BREAK_STEPS: readonly BreakStep[] = ['cue', 'levers', 'review'];

const hasText = (s: string | undefined) => (s?.trim() ?? '') !== '';

/** identityId undefined; precedingEntryId = precedingEntry(...)?.id; feelings []; hide []; block [];
 *  statementKind 'iAmNot'. */
export function newBreakDraft(data: AppData, entryId: Id, startedAt: ISODateTime): BreakDraft {
  const preceding = precedingEntry(data, entryId);
  return {
    entryId,
    ...(preceding ? { precedingEntryId: preceding.id } : {}),
    feelings: [],
    hide: [],
    block: [],
    statementKind: 'iAmNot',
    startedAt,
  };
}

/** At least one non-empty task text. */
export function canCommitBreak(draft: BreakDraft): boolean {
  return draft.hide.some(hasText) || draft.block.some(hasText);
}

/** levers and review: missing 'task' when hide and block hold no non-empty text. */
export function validateBreakStep(step: BreakStep, draft: BreakDraft): { ok: boolean; missing?: 'task' } {
  if (step === 'cue' || canCommitBreak(draft)) return { ok: true };
  return { ok: false, missing: 'task' };
}

/** Any task, feeling, need, people, statement text or optional text. The identity choice, the cue
 *  entry and the statement kind are one-tap choices, so they alone do not count as typed content. */
export function breakDraftHasContent(draft: BreakDraft): boolean {
  return (
    draft.hide.some(hasText) ||
    draft.block.some(hasText) ||
    draft.feelings.length > 0 ||
    draft.need !== undefined ||
    hasText(draft.needNote) ||
    hasText(draft.people) ||
    hasText(draft.statementText) ||
    hasText(draft.unattractive?.reframe) ||
    hasText(draft.unattractive?.pointAndCall) ||
    hasText(draft.unsatisfying?.partner) ||
    hasText(draft.unsatisfying?.consequence)
  );
}
