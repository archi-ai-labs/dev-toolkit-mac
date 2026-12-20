import type { Ref } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { Minute } from '../../domain/types';
import { Icon } from '../../ui/Icon';
import styles from './NowMarker.module.css';
import timeline from './Timeline.module.css';

/** "Bây giờ 07:40", emitted by buildTimeline only when bracketed by known times (SPEC §8.8 rule 4).
 *  The line between the day gone by and the rest of it: a filled Mực tím label, a 2px line and a dot on
 *  the spine that sends out a ring three times when it appears (2026-10-24: a 1px line read as faint).
 *  It takes focus after a jump to it (NowChip, Ngày's tab), so a screen reader reads the time. */
export function NowMarker({ nowMin }: { nowMin: Minute }) {
  const time = formatMin(nowMin);
  return (
    <li className={`${timeline.item} ${styles.now}`} data-now="" tabIndex={-1}>
      <span className={`${styles.rule} ${styles.lead}`} aria-hidden="true" />
      <span className={styles.dot} aria-hidden="true" />
      <time className={styles.label} dateTime={time}>
        {vi.today.nowLine(time)}
      </time>
      <span className={`${styles.rule} ${styles.tail}`} aria-hidden="true" />
    </li>
  );
}

/** "↓ Bây giờ 07:40": the now line's own label as a button that goes to it, beside the date and in the
 *  floating pill. The arrow points the way the line is. */
export function NowChip({
  nowMin,
  direction,
  onClick,
  ref,
}: {
  nowMin: Minute;
  direction: 'up' | 'down';
  onClick: () => void;
  ref?: Ref<HTMLButtonElement>;
}) {
  return (
    <button ref={ref} type="button" className={styles.chip} onClick={onClick}>
      <Icon name={direction === 'up' ? 'arrowUp' : 'arrowDown'} size={16} />
      <span className={styles.label}>{vi.today.nowLine(formatMin(nowMin))}</span>
    </button>
  );
}
