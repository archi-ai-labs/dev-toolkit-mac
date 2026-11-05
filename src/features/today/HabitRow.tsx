import { useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { feelToastLine, habitRowName, voteLine } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { shownIcon } from '../../domain/activityIcon';
import { clearDay, completeTask, logDay, setFeel, setSize } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { feelAskDue } from '../../domain/feel';
import { calendarCells, isLastPending } from '../../domain/rhythm';
import { currentLevel } from '../../domain/schedule';
import type { AppData, DateKey, Habit, Id, TimelineItem } from '../../domain/types';
import { tap } from '../../platform/device';
import { playCue, type Cue } from '../../platform/sound';
import { apply, revertUndo } from '../../store/appStore';
import { useData, useProgress, useSettings, useToday } from '../../store/selectors';
import { showToast, type ToastChoices } from '../../store/uiStore';
import { ActivityGlyph } from '../../ui/activityIcons';
import { cx } from '../../ui/cx';
import { CheckControl } from '../../ui/Tally';
import { WeekDots } from '../../ui/WeekDots';
import { MissedTwiceBlock } from '../habit/MissedTwiceBlock';
import { focusLost } from '../habit/useFocusWhenLost';
import styles from './HabitRow.module.css';
import { checkShape, lineA, lineC, lineCInputs, type LineCInputs } from './rowLines';
import timeline from './Timeline.module.css';

export type HabitItem = Extract<TimelineItem, { kind: 'habit' }>;

const VOTE_LINE_MS = 3000;

export interface HabitRowProps {
  item: HabitItem;
  /** The next timeline item is a habit chained under this one, so the connector continues down. */
  continuesChain: boolean;
  /** A habit whose anchor cannot be resolved: no branch, no anchor in its name. */
  orphan?: boolean;
  /** Above the now line: its spine segment is drawn as time gone by. */
  past?: boolean;
}

/** A built habit on the timeline, on a card: label + line A (place / bundle / vote line), line B (this
 *  week's seven dots and the count), line C (rhythm line, amber block or one-time task). SPEC §4 T1
 *  height budget, Flow C. */
export function HabitRow({ item, continuesChain, orphan = false, past = false }: HabitRowProps) {
  const { habit, stats } = item;
  const nav = useNav();
  const data = useData();
  const { today } = useToday();
  const settings = useSettings();
  const ackedToday = useProgress().rhythmAck[habit.id] === today;

  const action = currentLevel(habit, today).text;
  const statement = data.identities[habit.identityId]?.statement;
  const week = useMemo(
    () =>
      calendarCells(habit, data.checkIns, today, data.settings.backfillDays, 1).map((c) => ({
        date: c.date,
        done: c.status === 'done',
        isToday: c.isToday,
        // As on Tiến độ: a past or present paused day with nothing logged, never a future one.
        paused: c.paused && !c.isFuture && c.status === 'notCounted',
      })),
    [habit, data.checkIns, today, data.settings.backfillDays],
  );
  const daysDone = week.filter((d) => d.done).length;

  const [voteShown, setVoteShown] = useState(false);
  const voteTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(voteTimer.current), []);
  const [frozen, setFrozen] = useState<LineCInputs | null>(null);
  // Height of the amber block at the last tap, kept as an empty box while frozen inputs still ask for it.
  const amberRef = useRef<HTMLDivElement>(null);
  const [amberHold, setAmberHold] = useState<number | null>(null);
  const checkRef = useRef<HTMLSpanElement>(null);

  const done = stats.today === 'done';
  const showVote = voteShown && done;
  const live: LineCInputs = { day: today, state: stats.today, rhythm: stats.rhythm };
  const cInputs = lineCInputs(frozen, live);
  const a = lineA({
    location: habit.location,
    bundle: item.bundle,
    voteText: statement ? voteLine(statement) : undefined,
    showVote,
  });
  const c = lineC({ state: cInputs.state, rhythm: cInputs.rhythm, ackedToday, tasks: habit.tasks, today });
  // The frozen inputs only hold the row's height. What the amber block says and offers follows the live
  // rhythm, so a check-off that repairs the rhythm never leaves "Đã lỡ hai lần" and its actions behind.
  const amberLive = lineC({ state: live.state, rhythm: live.rhythm, ackedToday, tasks: habit.tasks, today })?.kind === 'amber';
  const shape = checkShape(stats.today, stats.rhythm);

  // An answer in the amber block ("Giữ nguyên, hôm nay tôi làm", a pause) removes the block, and the
  // pressed button with it; the row unmounts the block, so the row moves focus to its own check.
  const amberShown = c?.kind === 'amber' && amberLive;
  const hadAmber = useRef(amberShown);
  useEffect(() => {
    if (hadAmber.current && !amberShown && focusLost()) {
      checkRef.current?.querySelector('button')?.focus({ preventScroll: true });
    }
    hadAmber.current = amberShown;
  }, [amberShown]);

  const flashVote = () => {
    clearTimeout(voteTimer.current);
    setVoteShown(true);
    voteTimer.current = setTimeout(() => setVoteShown(false), VOTE_LINE_MS);
  };

  const onPress = () => {
    if (stats.today === 'paused') {
      nav.go(paths.habit(habit.id));
      return;
    }
    // Keep line C as it was before this tap (see lineCInputs) so the row never changes height.
    const snapshot = lineCInputs(frozen, live);
    const amberHeight = amberRef.current?.getBoundingClientRect().height ?? null;
    let cue: Cue;
    if (done) {
      if (!uncheck(habit.id, today)) return;
      setVoteShown(false);
      cue = 'erase';
    } else {
      // Asked before the check-off, which takes this habit off the pending ones too.
      cue = isLastPending(data, habit.id, today) ? 'square' : 'stroke';
      // pending, after a miss, skipped, or a bonus vote on an unscheduled / before-start day.
      if (!checkOff(data, habit, action, today)) return;
      flashVote();
    }
    setFrozen(snapshot);
    setAmberHold(amberHeight);
    tap(settings.haptics);
    playCue(cue, settings.sound);
  };

  const onTask = (taskId: Id) => {
    if (!run(() => apply(completeTask, { habitId: habit.id, taskId }))) return;
    showToast({ text: vi.today.taskDone });
  };

  const name = orphan || !item.anchorLabel ? action : habitRowName(item.anchorKind, item.anchorLabel, action);
  const icon = shownIcon({ label: action, icon: habit.icon }, habit.behavior);
  const showTime = settings.handedness === 'right' && habit.timeMin !== undefined;

  return (
    <li
      className={`${timeline.item} ${styles.habit} ${settings.handedness === 'left' ? styles.left : ''} ${past ? timeline.past : ''}`}
      data-habit-id={habit.id}
      data-past={past ? '' : undefined}
    >
      <span className={cx(styles.branch, icon !== 'dot' && styles.withIcon)} data-insert-part="branch" aria-hidden="true">
        {orphan ? null : item.chained ? <span className={styles.up} /> : <span className={styles.curve} />}
        {icon === 'dot' ? (
          <span className={styles.square} />
        ) : (
          <span className={styles.node}>
            <ActivityGlyph name={icon} size={14} />
          </span>
        )}
        {continuesChain ? <span className={styles.down} /> : null}
      </span>

      <div className={styles.body} data-insert-part="body">
        {showTime && habit.timeMin !== undefined ? (
          <time className={styles.time} dateTime={formatMin(habit.timeMin)} aria-hidden="true">
            {formatMin(habit.timeMin)}
          </time>
        ) : null}

        <button type="button" className={styles.labelHit} aria-label={name} onClick={() => nav.go(paths.habit(habit.id))}>
          <span className={styles.labelLine}>
            <span className={styles.label}>{action}</span>
            {item.isNew ? <span className={styles.new}>{vi.today.newMarker}</span> : null}
          </span>
          <span className={styles.lineA}>
            {a.place ? <span className={a.active === 'place' ? '' : styles.inactive}>{a.place}</span> : null}
            {a.unlocked ? (
              <span className={`${styles.unlocked} ${a.active === 'unlocked' ? '' : styles.inactive}`}>{a.unlocked}</span>
            ) : null}
            {/* Always laid out (hidden) so the vote line can never make the row taller. */}
            {a.vote ? <span className={`${styles.vote} ${a.active === 'vote' ? '' : styles.inactive}`}>{a.vote}</span> : null}
          </span>
        </button>

        <span className={styles.check} data-check="" ref={checkRef}>
          <CheckControl
            state={shape}
            label={vi.today.checkLabel(action)}
            stateLabel={vi.today.checkState[shape]}
            onPress={onPress}
          />
        </span>

        <div className={styles.lines}>
          <WeekDots
            days={week}
            label={vi.today.weekLabel(daysDone, stats.totalReps)}
            count={<span aria-hidden="true">{vi.today.tallyCount(stats.totalReps)}</span>}
            fresh={showVote}
          />
          {c?.kind === 'missedOnce' ? <p className={styles.rhythm}>{c.text}</p> : null}
          {c?.kind === 'task' ? (
            <label className={styles.task}>
              <input type="checkbox" checked={false} onChange={() => onTask(c.task.id)} />
              <span>{c.text}</span>
            </label>
          ) : null}
        </div>

        {c?.kind === 'amber' ? (
          <div
            ref={amberRef}
            className={cx(styles.amber, !amberLive && styles.amberHold)}
            style={!amberLive && amberHold ? ({ '--amber-hold': `${Math.round(amberHold)}px` } as CSSProperties) : undefined}
            aria-hidden={amberLive ? undefined : true}
          >
            {amberLive ? <MissedTwiceBlock habit={habit} stats={stats} placement="row" /> : null}
          </div>
        ) : null}

        <span role="status" className="visually-hidden">
          {showVote && a.vote ? a.vote : ''}
        </span>
      </div>
    </li>
  );
}

/** Runs a store command; a DomainError (e.g. the day rolled over mid-tap) leaves things as they were. */
function run(fn: () => unknown): boolean {
  try {
    fn();
    return true;
  } catch (e) {
    if (isDomainError(e)) return false;
    throw e;
  }
}

// The toast closes itself after any of its actions.
function undo() {
  revertUndo();
}

/** The check-off toast. When a feel ask is due (feelAskDue: at most once a week per habit and once a
 *  day overall), it also asks how the level felt; the check is saved first either way, so ignoring the
 *  question leaves only `feelAsked` on the check-in (SPEC §14.4 T1). */
function checkOff(data: AppData, habit: Habit, action: string, today: DateKey): boolean {
  const habitId = habit.id;
  const text = vi.today.logged(action);
  const ask = feelAskDue(data, habit, today);
  const ok = run(() =>
    apply(
      logDay,
      { habitId, date: today, status: 'done', size: 'twoMinute', ...(ask ? { askFeel: true as const } : {}) },
      { undoLabel: text },
    ),
  );
  if (!ok) return false;
  const choices = ask ? feelChoices(habitId, today, text) : undefined;
  showToast({
    text: ask ? feelToastLine(action) : text,
    actions: [
      { label: vi.today.doMore, onClick: () => doMore(habitId, today, choices) },
      { label: vi.common.undo, onClick: undo, undo: true },
    ],
    choices,
  });
  return true;
}

/** A pick extends the check-off's undo snapshot rather than replacing it, so "Hoàn tác" still restores
 *  the day as it was before the check-off, feel included. Once that snapshot is gone ("Làm nhiều hơn"),
 *  extendUndo finds no match and the pick applies unlabelled. */
function feelChoices(habitId: Id, date: DateKey, undoLabel: string): ToastChoices {
  return {
    habitId,
    date,
    onPick: (feel) => void run(() => apply(setFeel, { habitId, date, feel }, { extendUndo: undoLabel })),
  };
}

function doMore(habitId: Id, today: DateKey, choices: ToastChoices | undefined) {
  // "Làm nhiều hơn" is extra and never raises the bar; the row itself never shows the size. An open
  // feel question stays on the follow-up toast (setSize keeps feel and feelAsked).
  if (!run(() => apply(setSize, { habitId, date: today, size: 'more' }))) return;
  showToast(choices ? { text: vi.habit.feel.toastMore, choices } : { text: vi.today.doMoreDone });
}

function uncheck(habitId: Id, today: DateKey): boolean {
  const text = vi.today.unchecked;
  if (!run(() => apply(clearDay, { habitId, date: today }, { undoLabel: text }))) return false;
  showToast({ text, actions: [{ label: vi.common.undo, onClick: undo, undo: true }] });
  return true;
}
