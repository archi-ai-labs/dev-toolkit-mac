import { formatGap, formatSleep } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { Id } from '../../domain/types';
import { expandRun } from '../../store/uiStore';
import styles from './GapRow.module.css';
import timeline from './Timeline.module.css';

/** A gap of more than 120 minutes between two timed entries: dotted spine plus "5 tiếng". */
export function GapRow({ minutes }: { minutes: number }) {
  return <li className={`${timeline.item} ${timeline.dotted} ${styles.gap}`}>{formatGap(minutes)}</li>;
}

/** "{n} việc khác": a run of 4+ far-off entries. Tapping expands it for the session (expandRun). */
export function CollapsedRow({ entryIds, onExpand }: { entryIds: readonly Id[]; onExpand?: (firstId: Id) => void }) {
  const first = entryIds[0];
  return (
    <li className={`${timeline.item} ${timeline.dotted}`}>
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

/** "Ngủ, khoảng 7 giờ", shown last when both bookends have a time. */
export function SleepBand({ minutes }: { minutes: number }) {
  return <li className={`${timeline.item} ${timeline.noSpine} ${styles.sleep}`}>{vi.today.sleepBand(formatSleep(minutes))}</li>;
}
