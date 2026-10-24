import { useEffect, useState, type RefObject } from 'react';
import { vi } from '../../copy/vi';
import { currentLevel } from '../../domain/schedule';
import type { DateKey, Id, TimelineItem } from '../../domain/types';
import { useUIStore } from '../../store/uiStore';
import { Icon } from '../../ui/Icon';
import styles from './JumpPill.module.css';
import { pendingSummary, truncateChars } from './rowLines';
import { findHabitEl } from './scroll';

const NAME_MAX_CHARS = 24;
/** The band a row must reach to count as in view: clear of the pill at the top and the tab bar below. */
const IN_VIEW_MARGIN = '-72px 0px -96px 0px';

type Where = 'in' | 'above' | 'below';

/** "↑ Tiếp theo: Mở sách, đọc 1 trang" at the top of Ngày, pointing at the next pending habit while it
 *  is out of view, and gone while it is on screen (2026-10-24: at the bottom, white with a border, it
 *  read as a faint notice). Hidden when no habit is pending today. Without IntersectionObserver
 *  (jsdom) it always shows, pointing down. */
export function JumpPill(props: {
  items: readonly TimelineItem[];
  nextId: Id | undefined;
  today: DateKey;
  listRef: RefObject<HTMLOListElement | null>;
  onJump: (id: Id) => void;
}) {
  const { next } = pendingSummary(props.items, props.nextId);
  const where = useWhere(props.listRef, next?.id, props.items);
  // A toast takes the same place at the top; the pill steps aside until it is gone.
  const toast = useUIStore((s) => s.toast);
  if (!next || where === 'in' || toast) return null;
  const name = truncateChars(currentLevel(next, props.today).text, NAME_MAX_CHARS);
  return (
    <button type="button" className={styles.pill} onClick={() => props.onJump(next.id)}>
      <span className={styles.arrow}>
        <Icon name={where === 'above' ? 'arrowUp' : 'arrowDown'} size={16} />
      </span>
      <span className={styles.text}>{vi.today.jumpPill(name)}</span>
    </button>
  );
}

/** Where the habit row `id` is against the viewport. Rows re-render with the items, so it watches again
 *  when they change. */
function useWhere(listRef: RefObject<HTMLOListElement | null>, id: Id | undefined, items: unknown): Where {
  const [where, setWhere] = useState<Where>('below');
  useEffect(() => {
    const list = listRef.current;
    const row = list && id ? findHabitEl(list, id) : null;
    if (!row || typeof IntersectionObserver === 'undefined') return;
    const observer = new IntersectionObserver(
      ([e]) => {
        if (!e) return;
        if (e.isIntersecting) setWhere('in');
        else setWhere(e.boundingClientRect.top < (e.rootBounds?.top ?? 0) ? 'above' : 'below');
      },
      { rootMargin: IN_VIEW_MARGIN },
    );
    observer.observe(row);
    return () => observer.disconnect();
  }, [listRef, id, items]);
  return where;
}
