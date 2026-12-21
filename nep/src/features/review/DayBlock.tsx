import { useId } from 'react';
import { formatDateNumeric } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { ScorecardRun } from '../../domain/types';
import { Button } from '../../ui/Button';
import { SectionHeading } from '../../ui/Layout';
import { returnAttr } from './returnTo';
import styles from './review.module.css';

const r = vi.review;

/** The return key of "Kể lại ngày bình thường": S1's back lands on it. */
export const RERUN_RETURN = 'rerun';

/** R1 "Ngày bình thường" (SPEC §14.4 R1), shown only while a re-run is due (no run yet, or the latest
 *  is 28 days old). The button hands off to S1 through `onStart` (WeeklyReview owns the history). */
export function DayBlock({ lastRun, onStart }: { lastRun?: ScorecardRun; onStart: () => void }) {
  const headingId = useId();
  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <SectionHeading id={headingId}>{r.dayHeading}</SectionHeading>
      <p className={styles.line}>{lastRun ? r.dayDue(formatDateNumeric(lastRun.on)) : r.dayNever}</p>
      <div className={styles.actions} {...returnAttr(RERUN_RETURN)}>
        <Button variant="secondary" onClick={onStart}>
          {r.dayOpen}
        </Button>
      </div>
    </section>
  );
}
