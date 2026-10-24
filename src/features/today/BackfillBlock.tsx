import { useEffect, useId, useRef, useState } from 'react';
import { formatDateShort } from '../../copy/format';
import { vi } from '../../copy/vi';
import { dismissBackfill, logDay, type LogDayInput } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { currentLevel } from '../../domain/schedule';
import { addDays } from '../../domain/time';
import type { DateKey, Id } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import styles from './BackfillBlock.module.css';

const SHOWN = 3;

type Answer = 'done' | 'skipped' | 'missed';

function inputFor(habitId: Id, date: DateKey, answer: Answer): LogDayInput {
  switch (answer) {
    case 'done':
      return { habitId, date, status: 'done', size: 'twoMinute' };
    case 'skipped':
      return { habitId, date, status: 'skipped', reason: 'other' };
    case 'missed':
      return { habitId, date, status: 'missed' };
  }
}

/** Unlogged days inside the backfill window, newest first (Flow C step 2). One tap answers a row and
 *  it disappears. The word is always "chưa ghi": an unlogged day is not a miss until the user says so.
 *  `onLeave` runs when an answer or "Để sau" makes the whole block go away; the focused button goes
 *  with it, so the screen moves focus to something outside the block. `showLater={false}` drops
 *  "Để sau" where dismissing would mean nothing (R1's range-filtered block, SPEC §14.4). */
export function BackfillBlock({
  pending,
  onLeave,
  showLater = true,
}: {
  pending: readonly { habitId: Id; date: DateKey }[];
  onLeave?: () => void;
  showLater?: boolean;
}) {
  const data = useData();
  const { today } = useToday();
  const uid = useId();
  const [expanded, setExpanded] = useState(false);
  const listRef = useRef<HTMLUListElement>(null);
  const footRef = useRef<HTMLDivElement>(null);
  // Index of the row that was just answered: focus moves to whatever row now sits there.
  const refocus = useRef<number | null>(null);

  const rows = pending.filter((p) => data.habits[p.habitId] !== undefined);
  const visible = expanded ? rows : rows.slice(0, SHOWN);
  const more = rows.length - visible.length;

  useEffect(() => {
    const index = refocus.current;
    if (index === null) return;
    refocus.current = null;
    const items = listRef.current?.children;
    const target = items?.[Math.min(index, items.length - 1)];
    const button = target?.querySelector('button') ?? footRef.current?.querySelector('button');
    button?.focus();
  });

  const answer = (index: number, habitId: Id, date: DateKey, a: Answer) => {
    try {
      apply(logDay, inputFor(habitId, date, a));
    } catch (e) {
      if (isDomainError(e)) return; // the day left the backfill window; the row goes away on its own
      throw e;
    }
    // The last row answered empties the block, which unmounts before the refocus effect could run.
    if (rows.length <= 1) onLeave?.();
    else refocus.current = index;
  };

  const later = () => {
    apply(dismissBackfill, {});
    onLeave?.();
  };

  return (
    <div className={styles.block}>
      <ul className={styles.list} ref={listRef}>
        {visible.map((p, i) => {
          const habit = data.habits[p.habitId];
          if (!habit) return null;
          const level = currentLevel(habit, p.date).text;
          const text =
            p.date === addDays(today, -1)
              ? vi.today.backfillYesterday(level)
              : vi.today.backfillOn(formatDateShort(p.date), level);
          const textId = `${uid}-${i}`;
          return (
            <li key={`${p.habitId}|${p.date}`}>
              <p id={textId} className={styles.text}>
                {text}
              </p>
              <div role="group" aria-labelledby={textId} className={styles.answers}>
                <Button variant="secondary" size="sm" onClick={() => answer(i, p.habitId, p.date, 'done')}>
                  {vi.today.backfillDone}
                </Button>
                <Button variant="secondary" size="sm" onClick={() => answer(i, p.habitId, p.date, 'skipped')}>
                  {vi.today.backfillSkipped}
                </Button>
                <Button variant="secondary" size="sm" onClick={() => answer(i, p.habitId, p.date, 'missed')}>
                  {vi.today.backfillMissed}
                </Button>
              </div>
            </li>
          );
        })}
      </ul>
      <div className={styles.foot} ref={footRef}>
        {more > 0 ? (
          <Button variant="text" onClick={() => setExpanded(true)}>
            {vi.today.backfillMore(more)}
          </Button>
        ) : null}
        {showLater ? (
          <Button variant="text" onClick={later}>
            {vi.today.backfillLater}
          </Button>
        ) : null}
      </div>
    </div>
  );
}
