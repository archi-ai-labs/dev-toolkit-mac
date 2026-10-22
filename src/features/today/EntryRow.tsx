import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import type { TimelineItem } from '../../domain/types';
import styles from './EntryRow.module.css';
import timeline from './Timeline.module.css';

export type EntryItem = Extract<TimelineItem, { kind: 'entry' }>;

/** One observed entry: a single button that opens /entry/:id, plus its prep lines (no control). */
export function EntryRow({ item }: { item: EntryItem }) {
  const nav = useNav();
  const { entry, scheduledToday, prepLines, gapBeforePx } = item;
  const time = entry.timeMin === undefined ? undefined : formatMin(entry.timeMin);
  const name = vi.today.entryName(
    time,
    entry.label,
    entry.rating ? vi.common.ratingSpoken[entry.rating] : undefined,
    scheduledToday,
  );

  return (
    // Padding (not margin) carries the gap so the spine segment runs through it.
    <li className={timeline.item} data-entry-id={entry.id} style={gapBeforePx > 0 ? { paddingTop: gapBeforePx } : undefined}>
      <button type="button" className={styles.row} aria-label={name} onClick={() => nav.go(paths.entry(entry.id))}>
        <span className={styles.time} aria-hidden="true">
          {time ? <time dateTime={time}>{time}</time> : null}
        </span>
        <span className={`${styles.node} ${scheduledToday ? '' : styles.hollow}`} aria-hidden="true" />
        <span className={`${styles.label} ${scheduledToday ? '' : styles.dim}`}>{entry.label}</span>
        <span className={styles.glyph} aria-hidden="true">
          {entry.rating ? vi.common.ratingGlyph[entry.rating] : null}
        </span>
      </button>
      {prepLines.map((p) => (
        <p key={p.habitId} className={styles.prep}>
          {vi.today.prepLine(lowerFirst(p.text))}
        </p>
      ))}
    </li>
  );
}
