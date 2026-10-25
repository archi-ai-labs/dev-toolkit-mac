import { vi } from '../../copy/vi';
import type { Minute } from '../../domain/types';
import { useUIStore } from '../../store/uiStore';
import { Icon } from '../../ui/Icon';
import styles from './JumpPill.module.css';
import { NowChip } from './NowMarker';
import { quickNav, type Where } from './waiting';

/** The one floating pill at the top of Ngày, in two parts (2026-10-25, design "ngay-top"): "↑ 5" back
 *  to the waiting tray, and "↓ Bây giờ 13:11" to the now line; quickNav says which show, and the pill is
 *  gone when neither does. It replaced "Tiếp theo: …" (2026-10-24): the now line sits just above the
 *  next habit, and opening Ngày still scrolls to that habit. Without IntersectionObserver (jsdom) the
 *  tray and the header's chip count as in view, so the pill does not show inside TodayScreen.
 *  `jumping`: a smooth jump the screen started is still scrolling. */
export function JumpPill(props: {
  waiting: number;
  nowMin: Minute | undefined;
  tray: Where;
  now: Where;
  chip: Where;
  jumping: boolean;
  onUp: () => void;
  onNow: () => void;
}) {
  const nav = quickNav({
    trayAbove: props.tray === 'above',
    nowWhere: props.now,
    chipIn: props.chip === 'in',
    waiting: props.waiting,
    hasNow: props.nowMin !== undefined,
    jumping: props.jumping,
  });
  // A toast takes the same place at the top; the pill steps aside until it is gone.
  const toast = useUIStore((s) => s.toast);
  if (toast || (!nav.up && !nav.now)) return null;
  return (
    <div className={styles.pill}>
      {nav.up ? (
        <button type="button" className={styles.up} aria-label={vi.today.jumpUp(props.waiting)} onClick={props.onUp}>
          <Icon name="arrowUp" size={16} />
          <span className={styles.count}>{props.waiting}</span>
        </button>
      ) : null}
      {nav.up && nav.now ? <span className={styles.rule} aria-hidden="true" /> : null}
      {nav.now && props.nowMin !== undefined ? (
        <NowChip nowMin={props.nowMin} direction={nav.now} onClick={props.onNow} />
      ) : null}
    </div>
  );
}
