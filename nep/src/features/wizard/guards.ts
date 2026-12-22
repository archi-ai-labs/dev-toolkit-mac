import { basePath, paths } from '../../app/routes';
import { vi } from '../../copy/vi';
import { visibleSteps, WIZARD_STEPS } from '../../domain/draft';
import type { AppData, HabitDraft, WizardStep } from '../../domain/types';
import { hasListedDay } from './start';

export const isWizardStep = (s: string): s is WizardStep => (WIZARD_STEPS as readonly string[]).includes(s);

export interface Redirect {
  to: string;
  toast?: string;
  clear?: boolean;
  /** `to` is another step of the same wizard, so the history entry keeps its way out. */
  withinWizard?: boolean;
}

/** SPEC §3 route table and the Flow B rules, in that order: no draft, a day with only the bookends,
 *  ratings neither finished nor deferred, a re-anchor draft whose habit is gone, a step not shown. */
export function wizardRedirect(draft: HabitDraft | null, data: AppData, step: string): Redirect | null {
  if (!draft) return { to: basePath() };
  if (!hasListedDay(data)) return { to: paths.editDay, toast: vi.wizard.emptyDay };
  if (!data.progress.ratedAt) {
    return { to: data.progress.onboardingStep === 'done' ? paths.editDayRate : paths.onboarding.rate };
  }
  if (draft.mode === 'reanchor') {
    const h = draft.reanchorHabitId ? data.habits[draft.reanchorHabitId] : undefined;
    if (!h || h.lifecycle === 'retired') return { to: basePath(), clear: true };
  }
  const steps = visibleSteps(draft, data);
  if (!isWizardStep(step) || !steps.includes(step)) {
    return { to: paths.wizard(steps[0] ?? 'behavior'), withinWizard: true };
  }
  return null;
}
