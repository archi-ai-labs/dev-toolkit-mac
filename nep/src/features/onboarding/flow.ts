import { useCallback, useMemo } from 'react';
import { paths, useNav } from '../../app/routes';
import { spreadFirstHabitAnchors } from '../../domain/anchors';
import { setOnboardingStep } from '../../domain/commands';
import type { Candidate, OnboardingStep } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData } from '../../store/selectors';

type FlowStep = Exclude<OnboardingStep, 'done'>;

const STEP_PATH: Record<FlowStep, string> = {
  welcome: paths.onboarding.welcome,
  list: paths.onboarding.list,
  identity: paths.onboarding.identity,
  rate: paths.onboarding.rate,
  summary: paths.onboarding.summary,
};

/** Moves first-run onboarding to `step`. The App guard renders only the route matching
 *  progress.onboardingStep, so the step is written before navigating. Replace keeps the flow out of
 *  history: browser back can never land on a step the guard would bounce. */
export function useStepTo(): (step: FlowStep) => void {
  const { go } = useNav();
  return useCallback(
    (step: FlowStep) => {
      apply(setOnboardingStep, { step });
      go(STEP_PATH[step], { replace: true });
    },
    [go],
  );
}

/** spreadFirstHabitAnchors(data, 3) for O5 and for the "+ Thói quen" marks on a day with no habit yet:
 *  three picks over the day, and the rest of the usable entries. */
export function useFirstHabitAnchors(): { top: Candidate[]; rest: Candidate[] } {
  const data = useData();
  return useMemo(() => spreadFirstHabitAnchors(data, 3), [data]);
}

// #/edit-day/rate returns to #/edit-day when it finishes. When the list pass pushed it, going back in
// history gets there without leaving a duplicate #/edit-day entry behind; any other opener (the entry
// sheet, the wizard guard, a reload) gets a replace instead.
let rateOpenedFromList = false;

export function markRateOpenedFromList(): void {
  rateOpenedFromList = true;
}

/** Pure read, safe in a state initializer (StrictMode calls those twice). */
export function wasRateOpenedFromList(): boolean {
  return rateOpenedFromList;
}

/** RatePass clears the mark once mounted, so a later opener does not inherit it. */
export function clearRateOpenedFromList(): void {
  rateOpenedFromList = false;
}
