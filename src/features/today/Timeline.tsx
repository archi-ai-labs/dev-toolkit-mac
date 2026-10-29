import { useEffect, useState, type RefObject } from 'react';
import { diffDays } from '../../domain/time';
import type { Habit, HabitStats, Id, TimelineItem } from '../../domain/types';
import { useSettings, useToday } from '../../store/selectors';
import { EntryRow } from './EntryRow';
import { CollapsedRow, GapRow, SleepBand } from './GapRow';
import { HabitRow, type HabitItem } from './HabitRow';
import { NowMarker } from './NowMarker';
import { pastItems } from './past';
import { findEntryEl } from './scroll';
import styles from './Timeline.module.css';

const NO_MARKS: ReadonlySet<Id> = new Set();

/** The 24h day: buildTimeline() items rendered as one <ol> (SPEC §4 T1 "Timeline items"). The entries
 *  in `marked` carry the "+ Thói quen" pill, which calls onMark with the entry's id. */
export function Timeline(props: {
  items: readonly TimelineItem[];
  listRef: RefObject<HTMLOListElement | null>;
  marked?: ReadonlySet<Id>;
  onMark?: (entryId: Id) => void;
}) {
  const { items, listRef, marked = NO_MARKS, onMark } = props;
  // After a collapsed run expands, focus moves to its first entry instead of being lost with the button.
  const [focusEntry, setFocusEntry] = useState<Id | null>(null);
  const { nowMin } = useToday();
  const { dayStartMin } = useSettings();
  const pastCount = pastItems(items, nowMin, dayStartMin);

  useEffect(() => {
    const list = listRef.current;
    if (!focusEntry || !list) return;
    findEntryEl(list, focusEntry)?.querySelector('button')?.focus();
    setFocusEntry(null);
  }, [focusEntry, listRef, items]);

  return (
    <ol className={styles.timeline} ref={listRef}>
      {items.map((item, i) => {
        const next = items[i + 1];
        const past = i < pastCount;
        switch (item.kind) {
          case 'entry':
            return (
              <EntryRow
                key={`e:${item.entry.id}`}
                item={item}
                past={past}
                marked={marked.has(item.entry.id)}
                onMark={onMark}
              />
            );
          case 'habit':
            return (
              <HabitRow
                key={`h:${item.habit.id}`}
                item={item}
                continuesChain={next?.kind === 'habit' && next.chained}
                past={past}
              />
            );
          case 'now':
            return <NowMarker key="now" nowMin={item.nowMin} />;
          case 'gap':
            // A gap always precedes an entry; keying by it keeps the key stable as items change.
            return <GapRow key={`g:${next?.kind === 'entry' ? next.entry.id : i}`} minutes={item.minutes} past={past} />;
          case 'collapsed':
            return (
              <CollapsedRow key={`c:${item.entryIds[0] ?? i}`} entryIds={item.entryIds} onExpand={setFocusEntry} past={past} />
            );
          case 'sleep':
            return <SleepBand key="sleep" minutes={item.minutes} />;
          case 'orphans':
            return item.habits.map(({ habit, stats }) => <OrphanRow key={`h:${habit.id}`} habit={habit} stats={stats} />);
        }
      })}
    </ol>
  );
}

/** A habit whose anchor cannot be resolved (e.g. after a damaged import). Still checkable. `stats` comes
 *  from buildTimeline, so the rows share one reading of the check-ins. */
function OrphanRow({ habit, stats }: { habit: Habit; stats: HabitStats }) {
  const { today } = useToday();
  const wanted = habit.laws.attractive?.kind === 'bundle' ? habit.laws.attractive.wanted : undefined;
  const item: HabitItem = {
    kind: 'habit',
    habit,
    anchorLabel: '',
    anchorKind: 'action',
    chained: false,
    timeMin: habit.timeMin,
    stats,
    isNew: diffDays(today, habit.startDate) < 7,
    bundle: wanted ? { text: wanted, unlocked: stats.today === 'done' } : undefined,
    issues: [],
  };
  return <HabitRow item={item} continuesChain={false} orphan />;
}
