import { vi } from '../../copy/vi';
import type { Habit, HabitStats } from '../../domain/types';
import { BigCount } from '../../ui/SheetPages';
import { DotCalendar } from './DotCalendar';
import styles from './HabitSheet.module.css';

/** Tiến độ: one number, then the week. The number is every rep since the start and never resets
 *  after a miss, so it is no streak. */
export function ProgressPage({ habit, stats }: { habit: Habit; stats: HabitStats }) {
  return (
    <div className={styles.page}>
      <BigCount value={stats.totalReps} unit={vi.habit.progress.unit} built />
      <DotCalendar habit={habit} />
    </div>
  );
}
