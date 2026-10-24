import { formatGap, formatSleep } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { Id } from '../../domain/types';
import { expandRun } from '../../store/uiStore';
import { cx } from '../../ui/cx';
import styles from './GapRow.module.css';
import timeline from './Timeline.module.css';

/** A gap of more than 120 minutes between two timed entries: dotted spine plus "5 tiếng". */
export function GapRow({ minutes, past = false }: { minutes: number; past?: boolean }) {
  return (
    <li className={cx(timeline.item, timeline.dotted, past && timeline.past, styles.gap)} data-past={past ? '' : undefined}>
      {formatGap(minutes)}
    </li>
  );
}

/** "{n} việc khác": a run of 4+ far-off entries. Tapping expands it for the session (expandRun). */
export function CollapsedRow(props: { entryIds: readonly Id[]; onExpand?: (firstId: Id) => void; past?: boolean }) {
  const { entryIds, onExpand, past = false } = props;
  const first = entryIds[0];
  return (
    <li className={cx(timeline.item, timeline.dotted, past && timeline.past)} data-past={past ? '' : undefined}>
      <button
        type="button"
        className={styles.run}
        aria-expanded={false}
        onClick={() => {
          if (first === undefined) return;
          expandRun(first);
          onExpand?.(first);
        }}
      >
        {vi.today.collapsed(entryIds.length)}
      </button>
    </li>
  );
}

/** "Ngủ khoảng 7 tiếng", shown last when both bookends have a time. */
export function SleepBand({ minutes }: { minutes: number }) {
  return <li className={`${timeline.item} ${timeline.noSpine} ${styles.sleep}`}>{vi.today.sleepBand(formatSleep(minutes))}</li>;
}
