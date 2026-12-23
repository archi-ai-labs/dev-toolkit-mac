import { useCallback } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { askBuddy, inDevBuddy } from '../../platform/host';
import { useAppStore } from '../../store/appStore';
import { showToast } from '../../store/uiStore';
import { useStartHabit } from '../wizard/start';

/** The steps that add a habit by hand; before a day has been listed, the step of listing it that is next. */
export function useAddYourself(): () => void {
  const { go } = useNav();
  const startHabit = useStartHabit();
  return useCallback(() => {
    const step = useAppStore.getState().data.progress.onboardingStep;
    if (step === 'done') startHabit({});
    else go(paths.onboarding[step]);
  }, [go, startHabit]);
}

/** Opens the buddy's chat with `words` ready to send; it adds the habit once the user presses Áp dụng there. A
 *  browser has no buddy, so there it is the steps by hand. */
export function useAskBuddy(): (words: string) => void {
  const addYourself = useAddYourself();
  return useCallback(
    (words: string) => {
      if (!inDevBuddy()) {
        addYourself();
        return;
      }
      void askBuddy(words).then((ok) => {
        if (!ok) showToast({ text: vi.home.buddyOff, tone: 'info' });
      });
    },
    [addYourself],
  );
}
