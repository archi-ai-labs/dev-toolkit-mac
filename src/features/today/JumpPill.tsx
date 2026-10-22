import { vi } from '../../copy/vi';
import { currentLevel } from '../../domain/schedule';
import type { DateKey, Id, TimelineItem } from '../../domain/types';
import styles from './JumpPill.module.css';
import { pendingSummary, truncateChars } from './rowLines';

const NAME_MAX_CHARS = 18;

/** "Tiếp theo: Mở sách, đọc 1 tr…, còn 3". Hidden when no habit is pending today. */
export function JumpPill(props: { items: readonly TimelineItem[]; nextId: Id | undefined; today: DateKey; onJump: (id: Id) => void }) {
  const { count, next } = pendingSummary(props.items, props.nextId);
  if (!next) return null;
  const name = truncateChars(currentLevel(next, props.today).text, NAME_MAX_CHARS);
  return (
    <button type="button" className={styles.pill} onClick={() => props.onJump(next.id)}>
      {vi.today.jumpPill(name, count)}
    </button>
  );
}
