import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { Minute } from '../../domain/types';
import styles from './NowMarker.module.css';
import timeline from './Timeline.module.css';

/** "Bây giờ 07:40", emitted by buildTimeline only when bracketed by known times (SPEC §8.8 rule 4). */
export function NowMarker({ nowMin }: { nowMin: Minute }) {
  const time = formatMin(nowMin);
  return (
    <li className={`${timeline.item} ${styles.now}`} data-now="">
      <span className={`${styles.rule} ${styles.lead}`} aria-hidden="true" />
      <time dateTime={time}>{vi.today.nowLine(time)}</time>
      <span className={`${styles.rule} ${styles.tail}`} aria-hidden="true" />
    </li>
  );
}
