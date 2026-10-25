import { useEffect, useId, useRef, useState, type RefObject } from 'react';
import { formatDateShort } from '../../copy/format';
import { vi } from '../../copy/vi';
import { shownIcon } from '../../domain/activityIcon';
import { dismissBackfill, logDay, type LogDayInput } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { currentLevel } from '../../domain/schedule';
import { addDays } from '../../domain/time';
import type { DateKey, Id } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { ActivityGlyph } from '../../ui/activityIcons';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import styles from './BackfillBlock.module.css';
import { backfillRows } from './waiting';
import tray from './WaitingTray.module.css';

const SHOWN = 3;
/** After an answer on the card, taps are ignored this long: the next day takes the same place, and a
 *  double tap would answer it too. */
const ANSWER_GUARD_MS = 400;

type Answer = 'done' | 'skipped' | 'missed';
type Pending = { habitId: Id; date: DateKey };

interface BackfillProps {
  pending: readonly Pending[];
  onLeave?: () => void;
  showLater?: boolean;
}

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

/** False when the day has left the backfill window; its row then goes away on its own. */
function logAnswer(habitId: Id, date: DateKey, answer: Answer): boolean {
  try {
    apply(logDay, inputFor(habitId, date, answer));
    return true;
  } catch (e) {
    if (isDomainError(e)) return false;
    throw e;
  }
}

/** A tap counts unless it comes within ANSWER_GUARD_MS of the last one that did (kept in `last`). */
function countsAsTap(last: RefObject<number>): boolean {
  const now = Date.now();
  if (now - last.current < ANSWER_GUARD_MS) return false;
  last.current = now;
  return true;
}

function later(onLeave: (() => void) | undefined) {
  apply(dismissBackfill, {});
  onLeave?.();
}

/** Unlogged days inside the backfill window, newest first (Flow C step 2). One tap answers a day.
 *  The word is always "chưa ghi": an unlogged day is not a miss until the user says so. `onLeave` runs
 *  when an answer or "Để sau" makes the whole block go away; the focused button goes with it, so the
 *  screen moves focus to something outside the block. `showLater={false}` drops "Để sau" where
 *  dismissing would mean nothing (R1's range-filtered block, SPEC §14.4). `mode="one"` is the card of
 *  Ngày's waiting tray, one day at a time; the default list is R1's. */
export function BackfillBlock({ mode = 'list', ...props }: BackfillProps & { mode?: 'list' | 'one' }) {
  return mode === 'one' ? <BackfillCard {...props} /> : <BackfillList {...props} />;
}

/** R1: three rows, then "Xem thêm"; an answered row disappears. */
function BackfillList({ pending, onLeave, showLater = true }: BackfillProps) {
  const data = useData();
  const { today } = useToday();
  const uid = useId();
  const [expanded, setExpanded] = useState(false);
  const listRef = useRef<HTMLUListElement>(null);
  const footRef = useRef<HTMLDivElement>(null);
  // Index of the row focus moves to: the one now where an answered row was, or the first row "Xem
  // thêm" brought in (the button itself goes away).
  const refocus = useRef<number | null>(null);

  const rows = backfillRows(pending, data.habits);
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
    if (!logAnswer(habitId, date, a)) return;
    // The last row answered empties the block, which unmounts before the refocus effect could run.
    if (rows.length <= 1) onLeave?.();
    else refocus.current = index;
  };

  const showMore = () => {
    refocus.current = visible.length;
    setExpanded(true);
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
          <Button variant="text" onClick={showMore}>
            {vi.today.backfillMore(more)}
          </Button>
        ) : null}
        {showLater ? (
          <Button variant="text" onClick={() => later(onLeave)}>
            {vi.today.backfillLater}
          </Button>
        ) : null}
      </div>
    </div>
  );
}

/** Ngày: one card, the newest day first. Row 1 is the day, the yellow count of days left (from 2) and
 *  "Để sau"; row 2 the habit, on its icon disc; row 3 the three answers, none filled, since they weigh
 *  the same. An answer brings in the next day where this one was, fading in, with focus on its first
 *  answer. */
function BackfillCard({ pending, onLeave, showLater = true }: BackfillProps) {
  const data = useData();
  const { today } = useToday();
  const dayRef = useRef<HTMLDivElement>(null);
  const lastTap = useRef(Number.NEGATIVE_INFINITY);
  const refocus = useRef(false);
  // Only a day that follows an answer fades in, not the first one.
  const [answered, setAnswered] = useState(false);

  useEffect(() => {
    if (!refocus.current) return;
    refocus.current = false;
    dayRef.current?.querySelector('button')?.focus();
  });

  const rows = backfillRows(pending, data.habits);
  const p = rows[0];
  const habit = p ? data.habits[p.habitId] : undefined;
  if (!p || !habit) return null;

  const level = currentLevel(habit, p.date).text;
  const icon = shownIcon({ label: level, icon: habit.icon }, habit.behavior);
  const yesterday = p.date === addDays(today, -1);
  const day = formatDateShort(p.date);

  const answer = (a: Answer) => {
    if (!countsAsTap(lastTap) || !logAnswer(p.habitId, p.date, a)) return;
    // The last day answered empties the card, which unmounts before the refocus effect could run.
    if (rows.length <= 1) {
      onLeave?.();
      return;
    }
    refocus.current = true;
    setAnswered(true);
  };

  return (
    <div className={cx(tray.card, styles.card)}>
      <div className={styles.head}>
        <p className={styles.day}>{yesterday ? vi.today.backfillYesterdayShort : vi.today.backfillDayShort(day)}</p>
        {rows.length >= 2 ? (
          <span className={styles.count}>
            <span aria-hidden="true">{rows.length}</span>
            <span className="visually-hidden">{vi.today.backfillLeft(rows.length)}</span>
          </span>
        ) : null}
        {showLater ? (
          <Button variant="text" className={styles.later} onClick={() => later(onLeave)}>
            {vi.today.backfillLater}
          </Button>
        ) : null}
      </div>
      <div ref={dayRef} key={`${p.habitId}|${p.date}`} className={cx(styles.current, answered && styles.enter)}>
        <p className={styles.habit}>
          <span className={styles.disc} aria-hidden="true">
            {icon === 'dot' ? <span className={styles.square} /> : <ActivityGlyph name={icon} size={14} />}
          </span>
          <span className={styles.habitName}>{level}</span>
        </p>
        <div
          role="group"
          aria-label={yesterday ? vi.today.backfillYesterday(level) : vi.today.backfillOn(day, level)}
          className={styles.answers}
        >
          <Button variant="secondary" size="sm" onClick={() => answer('done')}>
            {vi.today.backfillDone}
          </Button>
          <Button variant="secondary" size="sm" onClick={() => answer('skipped')}>
            {vi.today.backfillSkipped}
          </Button>
          <Button variant="secondary" size="sm" onClick={() => answer('missed')}>
            {vi.today.backfillMissed}
          </Button>
        </div>
      </div>
    </div>
  );
}
