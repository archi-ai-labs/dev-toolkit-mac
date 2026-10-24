import { vi } from '../../copy/vi';
import type { Habit, HabitStats } from '../../domain/types';
import { cx } from '../../ui/cx';
import { DotCalendar } from './DotCalendar';
import styles from './HabitSheet.module.css';

/** Tiến độ: one number, then the week. The number is every rep since the start and never resets
 *  after a miss, so it is no streak. */
export function ProgressPage({ habit, stats }: { habit: Habit; stats: HabitStats }) {
  const n = stats.totalReps;
  return (
    <div className={styles.page}>
      <p className={styles.count}>
        <span className={cx(styles.number, n > 0 && styles.built)}>{n}</span> <span className={styles.unit}>{vi.habit.progress.unit}</span>
      </p>
      <DotCalendar habit={habit} />
    </div>
  );
}
