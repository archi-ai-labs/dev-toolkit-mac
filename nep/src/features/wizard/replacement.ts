import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { isLive, replacementNeed } from '../../domain/breakPlan';
import type { AppData, HabitDraft } from '../../domain/types';
import { clause } from './helpers';

/** What a replacement-habit draft says about the habit it replaces (SPEC §13.4 hand-off). */
export interface ReplacementContext {
  /** Label of the '−' entry being cut down. */
  label: string;
  /** The need that entry meets, lower-cased; undefined when none was written down. */
  need?: string;
  /** Behavior suggestions for that need (or for the feelings, when no need was chosen). */
  chips: readonly string[];
}

/** The live plan named by draft.breakPlanId, read for the wizard. A plan that has ended meanwhile
 *  gives nothing, because createHabitFromDraft would not link the habit to it either. */
export function replacementFor(draft: HabitDraft, data: AppData): ReplacementContext | undefined {
  const plan = draft.breakPlanId === undefined ? undefined : data.breakPlans[draft.breakPlanId];
  if (!plan || !isLive(plan)) return undefined;
  const label = clause(data.entries[plan.entryId]?.label ?? '');
  if (!label) return undefined;
  // "Khác" says nothing on its own; the note the user wrote under it does.
  const need = clause(
    plan.need === 'other' ? (plan.needNote ?? '') : plan.need ? vi.breakPlan.cue.needs[plan.need] : '',
  );
  const key = replacementNeed(plan);
  return {
    label,
    ...(need ? { need: lowerFirst(need) } : {}),
    chips: key ? vi.wizard.replacement.chips[key] : [],
  };
}
