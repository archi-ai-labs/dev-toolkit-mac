import { useId, useRef, useState, type ReactNode, type RefObject } from 'react';
import { formatDateShort } from '../../copy/format';
import { lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { resumeHabit } from '../../domain/commands';
import { feelAskDue } from '../../domain/feel';
import { getCheckIn, isLastPending } from '../../domain/rhythm';
import { currentLevel } from '../../domain/schedule';
import { addDays } from '../../domain/time';
import type { Habit, HabitStats, SkipReason } from '../../domain/types';
import { tap } from '../../platform/device';
import { playCue } from '../../platform/sound';
import { apply } from '../../store/appStore';
import { useData, useSettings, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { ChipRow } from '../../ui/Field';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { attempt, markDone, markRest, setDoneSize, unmark } from './actions';
import { FeelGroup } from './FeelGroup';
import common from './habit.module.css';
import styles from './TodayControls.module.css';
import { useFocusWhenLost } from './useFocusWhenLost';

const t = vi.habit.today;
const REASONS: readonly SkipReason[] = ['sick', 'rest', 'travel', 'other'];

/** "Hôm nay", the card at the top of the habit sheet: pending (Đã làm, Hôm nay nghỉ + reasons), done (the "làm nhiều hơn"
 *  toggle, Bỏ đánh dấu, the feel group), skipped (Bỏ ghi nghỉ), and the quieter states: a bonus
 *  "Đã làm" on a day off the schedule or before the start, and "Tiếp tục" while paused.
 *  SPEC §4 T1b "Hôm nay", Flow C steps 3–6, §14.4 T1b. */
export function TodayControls({
  habit,
  stats,
  headingRef,
}: {
  habit: Habit;
  stats: HabitStats;
  /** The "Hôm nay" heading, for the sheet to send focus to (the amber block above it uses it). */
  headingRef?: RefObject<HTMLHeadingElement | null>;
}) {
  const data = useData();
  const { today } = useToday();
  const { haptics, sound } = useSettings();
  const [resting, setResting] = useState(false);
  // The sheet's own Đã làm asked how the level felt: the feel group below opens expanded.
  const [asked, setAsked] = useState(false);
  const reasonsId = useId();
  const action = currentLevel(habit, today).text;
  const checkIn = getCheckIn(data.checkIns, habit.id, today);
  const more = checkIn?.status === 'done' && checkIn.size === 'more';

  // Each state has its own controls, so the one just pressed is gone after the change. Focus then
  // waits on the heading of this section (unless the toast took it for "Hoàn tác"), not on <body>.
  const ownHeading = useRef<HTMLHeadingElement | null>(null);
  const heading = headingRef ?? ownHeading;
  const arm = useFocusWhenLost(stats.today, () => heading.current);
  const changed = (ok: unknown): boolean => {
    if (ok) arm();
    return !!ok;
  };

  const done = () => {
    const ask = feelAskDue(data, habit, today);
    const last = isLastPending(data, habit.id, today);
    if (!changed(markDone(habit.id, today, action, { askFeel: ask }))) return;
    setAsked(ask);
    tap(haptics);
    playCue(last ? 'square' : 'stroke', sound);
  };

  // A bonus rep (off the schedule, before the start) is offered more quietly than a due one.
  const doneButton = (
    <Button variant="secondary" block onClick={done}>
      {t.markDone}
    </Button>
  );

  let body: ReactNode;
  switch (stats.today) {
    case 'pending':
      body = (
        <>
          <p className={common.meta}>{t.pending}</p>
          <Button variant="primary" onClick={done}>
            {t.markDone}
          </Button>
          <Button
            variant="text"
            className={styles.rest}
            aria-expanded={resting}
            aria-controls={reasonsId}
            onClick={() => setResting((r) => !r)}
          >
            {t.rest}
          </Button>
          <div id={reasonsId} hidden={!resting}>
            {resting ? (
              <ChipRow
                chips={REASONS.map((r) => ({ key: r, label: t.restReasons[r] }))}
                onPick={(key) => {
                  const reason = REASONS.find((r) => r === key);
                  if (reason && changed(markRest(habit.id, today, reason))) setResting(false);
                }}
              />
            ) : null}
          </div>
        </>
      );
      break;
    case 'done':
      body = (
        <>
          <p className={common.line}>{t.done}</p>
          <div className={common.actions}>
            <Button
              variant="text"
              aria-pressed={more}
              className={more ? styles.pressed : undefined}
              onClick={() => setDoneSize(habit.id, today, more ? 'twoMinute' : 'more')}
            >
              {more ? <Icon name="check" size={20} /> : null}
              {t.doMore}
            </Button>
            <Button
              variant="text"
              onClick={() => {
                if (!changed(unmark(habit.id, today))) return;
                setAsked(false);
                playCue('erase', sound);
              }}
            >
              {t.unmark}
            </Button>
          </div>
          <FeelGroup habit={habit} date={today} defaultOpen={asked} />
        </>
      );
      break;
    case 'skipped': {
      const reason = checkIn?.status === 'skipped' ? checkIn.reason : 'other';
      body = (
        <>
          <p className={common.line}>{t.skipped(t.restReasonsSpoken[reason])}</p>
          <div className={common.actions}>
            <Button variant="text" onClick={() => changed(unmark(habit.id, today))}>
              {t.unskip}
            </Button>
          </div>
        </>
      );
      break;
    }
    case 'notScheduled':
      body = (
        <>
          <p className={common.line}>{t.notScheduled}</p>
          {doneButton}
        </>
      );
      break;
    case 'beforeStart': {
      const day = habit.startDate === addDays(today, 1) ? t.tomorrow : lowerFirst(formatDateShort(habit.startDate));
      body = (
        <>
          <p className={common.line}>{t.beforeStart(day)}</p>
          {doneButton}
        </>
      );
      break;
    }
    case 'paused': {
      const from = habit.pauses.at(-1)?.from;
      const since = !from || from === today ? t.sinceToday : lowerFirst(formatDateShort(from));
      body = (
        <>
          <p className={common.line}>{t.paused(since)}</p>
          <div className={common.actions}>
            <Button variant="secondary" onClick={() => changed(attempt(() => apply(resumeHabit, { id: habit.id })))}>
              {t.resume}
            </Button>
          </div>
        </>
      );
      break;
    }
  }

  return (
    <section className={cx(common.section, styles.card)}>
      <h3 ref={heading} tabIndex={-1} className={common.heading}>
        {t.heading}
      </h3>
      <div className={styles.body}>{body}</div>
    </section>
  );
}
