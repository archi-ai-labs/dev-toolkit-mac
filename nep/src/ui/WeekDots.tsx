import type { ReactNode } from 'react';
import type { DateKey } from '../domain/types';
import { cx } from './cx';
import styles from './WeekDots.module.css';

export interface WeekDay {
  date: DateKey;
  done: boolean;
  isToday: boolean;
  /** Inside a pause, an away stretch included: a hollow Chì ring, counted neither way. */
  paused?: boolean;
}

/** This week as seven dots, Monday first: Mực tím on a day something was done, today ringed in Mực.
 *  The strip is one image read as `label`; `count` follows it in Chì. `fresh` pops today's dot in, right
 *  after a check-off. A small, quiet stand-in for T1b's week of marks, on a habit row and on Bản thân. */
export function WeekDots(props: { days: readonly WeekDay[]; label: string; count?: ReactNode; fresh?: boolean }) {
  const { days, label, count, fresh } = props;
  return (
    <div className={styles.week}>
      <span role="img" aria-label={label} className={styles.dots}>
        {days.map((d) => (
          <span key={d.date} className={cx(styles.dot, d.done && styles.done, !d.done && d.paused && styles.paused, d.isToday && styles.today, fresh && d.isToday && styles.fresh)} />
        ))}
      </span>
      {count}
    </div>
  );
}
