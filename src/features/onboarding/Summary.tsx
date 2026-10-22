import { useId, useMemo } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { completeOnboarding } from '../../domain/commands';
import { ratingCounts } from '../../domain/scorecard';
import { requestPersist } from '../../platform/device';
import { apply, useAppStore } from '../../store/appStore';
import { Button } from '../../ui/Button';
import { Screen, SectionHeading } from '../../ui/Layout';
import { AnchorSuggestions } from './AnchorSuggestions';
import { useFirstHabitAnchors } from './flow';
import s from './Summary.module.css';

// Best effort: the browser may refuse, and nothing depends on the answer.
const askPersistentStorage = () => void requestPersist().catch(() => false);

/** O5 Đây là một ngày của bạn (#/onboarding/summary). SPEC §4 O5. */
export function Summary() {
  const t = vi.onboarding.summary;
  const nav = useNav();
  const headingId = useId();
  const entries = useAppStore((st) => st.data.entries);
  const counts = useMemo(() => ratingCounts(entries), [entries]);
  const hasSuggestions = useFirstHabitAnchors().length > 0;

  // Leaving either way ends onboarding first: the App guard only lets '/' and the wizard through once
  // onboardingStep is 'done'.
  const finish = () => apply(completeOnboarding, {});

  const seeDay = () => {
    finish();
    nav.go(paths.today, { replace: true });
    askPersistentStorage();
  };

  const footer = (
    <Button variant="secondary" block onClick={seeDay}>
      {t.seeDay}
    </Button>
  );

  return (
    <Screen title={t.title} titleSize="question" focusTitle footer={footer}>
      <p className={s.counts}>{vi.onboarding.counts(counts.plus, counts.minus, counts.neutral, counts.unrated)}</p>
      <p className={s.body}>{t.body}</p>

      <section className={s.attach} aria-labelledby={headingId}>
        <SectionHeading id={headingId}>{t.attachTitle}</SectionHeading>
        {hasSuggestions && <p className={s.body}>{t.attachBody}</p>}
        <AnchorSuggestions onBeforeStart={finish} onPicked={askPersistentStorage} />
      </section>
    </Screen>
  );
}
