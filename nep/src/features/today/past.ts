import { dayRel } from '../../domain/time';
import type { Minute, TimelineItem } from '../../domain/types';

/** How many leading items are past: those above the now line, or all of them once the day's last timed
 *  entry has gone by (the now line only shows between two known times, SPEC §8.8 rule 4). */
export function pastItems(items: readonly TimelineItem[], nowMin: Minute, dayStartMin: Minute): number {
  const now = items.findIndex((it) => it.kind === 'now');
  if (now >= 0) return now;
  let last: Minute | undefined;
  for (const it of items) if (it.kind === 'entry' && it.entry.timeMin !== undefined) last = it.entry.timeMin;
  return last !== undefined && dayRel(nowMin, dayStartMin) >= dayRel(last, dayStartMin) ? items.length : 0;
}
