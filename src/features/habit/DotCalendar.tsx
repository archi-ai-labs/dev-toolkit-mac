import { useId, useMemo, useState } from 'react';
import { formatDateShort, formatDayMonth, weekdayShort } from '../../copy/format';
import { vi } from '../../copy/vi';
import { clearDay, logDay } from '../../domain/commands';
import { calendarCells, checkInKey } from '../../domain/rhythm';
import { isScheduled } from '../../domain/schedule';
import { diffDays, weekdayOf, weekStart } from '../../domain/time';
import type { CalendarCell, DateKey, Habit } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { Dialog } from '../../ui/Overlay';
import { attempt } from './actions';
import styles from './DotCalendar.module.css';
import common from './habit.module.css';

const MAX_WEEKS = 5;

/** Weeks from the habit's first week to this week, at most MAX_WEEKS. A habit started yesterday has
 *  no earlier weeks to offer. */
function weeksShown(habit: Habit, today: DateKey): number {
  const since = diffDays(weekStart(today), weekStart(habit.startDate)) / 7;
  return Math.min(MAX_WEEKS, Math.max(1, since + 1));
}

/** Shape is the signal (SPEC §4 T1b Tiến độ); colour never carries meaning on its own. */
type Shape = 'done' | 'more' | 'missed' | 'unconfirmed' | 'skipped' | 'paused' | 'blank' | 'future';
const LEGEND: readonly ('done' | 'missed' | 'skipped')[] = ['done', 'missed', 'skipped'];

/** A due today with nothing logged is the dashed "chưa ghi" ring, like a past day left open. */
function shapeOf(cell: CalendarCell, dueToday: boolean): Shape {
  if (cell.isFuture) return 'future';
  switch (cell.status) {
    case 'done':
      return cell.size === 'more' ? 'more' : 'done';
    case 'missed':
    case 'implicitMiss':
      return 'missed';
    case 'unconfirmed':
      return 'unconfirmed';
    case 'skipped':
      return 'skipped';
    case 'notCounted':
      if (cell.paused) return 'paused';
      return cell.isToday && dueToday ? 'unconfirmed' : 'blank';
  }
}

/** "Thứ Ba 21/10: đã làm". */
function cellLabel(cell: CalendarCell, shape: Shape): string {
  const c = vi.habit.calendar;
  const word = shape === 'blank' ? c.words.notScheduled : c.words[shape];
  const day = formatDateShort(cell.date);
  return cell.isToday ? c.cellToday(day, word) : c.cell(day, word);
}

/** This week as seven marks over their weekdays, three one-word marks under it, and the earlier weeks
 *  behind "Các tuần trước". A day inside the backfill window is a 44px button that opens a small menu:
 *  Đã làm / Nghỉ có lý do / Lỡ / Chưa ghi. */
export function DotCalendar({ habit }: { habit: Habit }) {
  const data = useData();
  const { today } = useToday();
  const headingId = useId();
  const earlierId = useId();
  const [menuFor, setMenuFor] = useState<{ date: string; label: string } | null>(null);
  const [showEarlier, setShowEarlier] = useState(false);
  const { backfillDays } = data.settings;
  const count = weeksShown(habit, today);
  const dueToday = isScheduled(habit, today);
  const p = vi.habit.progress;

  const weeks = useMemo(() => {
    const cells = calendarCells(habit, data.checkIns, today, backfillDays, count);
    return Array.from({ length: count }, (_, i) => cells.slice(i * 7, i * 7 + 7));
  }, [habit, data.checkIns, today, backfillDays, count]);
  const thisWeek = weeks.at(-1) ?? [];
  // Newest first, under the toggle.
  const earlier = weeks.slice(0, -1).reverse();
  const open = (label: string, date: string) => setMenuFor({ date, label });

  return (
    <>
      <section className={common.section} aria-labelledby={headingId}>
        <h3 id={headingId} className={common.heading}>
          {p.thisWeek}
        </h3>
        <Week cells={thisWeek} labelledBy={headingId} dueToday={dueToday} onOpen={open} weekdays />
        <Legend paused={weeks.some((w) => w.some((cell) => shapeOf(cell, dueToday) === 'paused'))} />
      </section>
      {earlier.length > 0 ? (
        <section className={common.section}>
          <Button
            variant="text"
            className={styles.toggle}
            aria-expanded={showEarlier}
            aria-controls={earlierId}
            onClick={() => setShowEarlier((s) => !s)}
          >
            {p.earlier}
            <span className={cx(styles.chevron, showEarlier && styles.chevronOpen)}>
              <Icon name="chevron" size={16} />
            </span>
          </Button>
          <div id={earlierId} hidden={!showEarlier} className={styles.earlier}>
            {showEarlier
              ? earlier.map((week) => <EarlierWeek key={week[0]?.date} cells={week} dueToday={dueToday} onOpen={open} />)
              : null}
          </div>
        </section>
      ) : null}
      {menuFor ? (
        <DayMenu habitId={habit.id} date={menuFor.date} title={menuFor.label} onClose={() => setMenuFor(null)} />
      ) : null}
    </>
  );
}

function EarlierWeek(props: { cells: readonly CalendarCell[]; dueToday: boolean; onOpen: (label: string, date: string) => void }) {
  const id = useId();
  const first = props.cells[0];
  const last = props.cells.at(-1);
  if (!first || !last) return null;
  return (
    <div className={styles.earlierWeek}>
      <h4 id={id} className={styles.range}>
        {vi.habit.progress.weekRange(formatDayMonth(first.date), formatDayMonth(last.date))}
      </h4>
      <Week cells={props.cells} labelledBy={id} dueToday={props.dueToday} onOpen={props.onOpen} />
    </div>
  );
}

/** Seven columns; this week also writes each weekday under its mark, and "Nay" under today's. */
function Week(props: {
  cells: readonly CalendarCell[];
  labelledBy: string;
  dueToday: boolean;
  onOpen: (label: string, date: string) => void;
  weekdays?: boolean;
}) {
  const { cells, labelledBy, dueToday, onOpen, weekdays } = props;
  return (
    <ol className={styles.week} aria-labelledby={labelledBy}>
      {cells.map((cell) => (
        <li key={cell.date} className={styles.cell}>
          <Day cell={cell} dueToday={dueToday} onOpen={onOpen} />
          {weekdays ? (
            <span className={cx(styles.weekday, cell.isToday && styles.weekdayToday)} aria-hidden="true">
              {cell.isToday ? vi.habit.progress.today : weekdayShort(weekdayOf(cell.date))}
            </span>
          ) : null}
        </li>
      ))}
    </ol>
  );
}

function Day(props: { cell: CalendarCell; dueToday: boolean; onOpen: (label: string, date: string) => void }) {
  const { cell, dueToday, onOpen } = props;
  const shape = shapeOf(cell, dueToday);
  const label = cellLabel(cell, shape);
  const className = cx(styles.day, cell.isToday && styles.today);
  const mark = <Mark shape={shape} />;
  if (!cell.loggable || cell.isFuture) {
    return (
      <span role="img" aria-label={label} className={className} data-shape={shape}>
        {mark}
      </span>
    );
  }
  return (
    <button type="button" aria-label={label} className={className} data-shape={shape} onClick={() => onOpen(label, cell.date)}>
      {mark}
    </button>
  );
}

/** Always the same three marks, so the row reads the same before and after the first rep; a fourth,
 *  "tạm dừng", only while a paused day is on the calendar. */
function Legend({ paused }: { paused: boolean }) {
  const c = vi.habit.calendar;
  const marks: readonly (typeof LEGEND[number] | 'paused')[] = paused ? [...LEGEND, 'paused'] : LEGEND;
  return (
    <ul className={styles.legend} aria-label={c.legendName}>
      {marks.map((s) => (
        <li key={s} className={styles.legendItem}>
          <Mark shape={s} size={14} />
          {c.legend[s]}
        </li>
      ))}
    </ul>
  );
}

/** 24px marks on a 24 grid: a filled Mực tím disc with a check for a rep, a Chì ring with a cross for
 *  a miss, a dashed ring for a day still open, a soft disc with a moon for a rest, a dot otherwise. */
function Mark({ shape, size = 24 }: { shape: Shape; size?: number }) {
  return (
    <svg className={styles.mark} width={size} height={size} viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      {shape === 'done' && (
        <>
          <circle className={styles.fill} cx="12" cy="12" r="11" />
          <path className={styles.onFill} d="M8 12.25l2.75 2.75L16.25 9.5" />
        </>
      )}
      {shape === 'more' && (
        <>
          <circle className={styles.fill} cx="12" cy="12" r="8.75" />
          <circle className={styles.ringViolet} cx="12" cy="12" r="11.25" />
          <path className={styles.onFill} d="M8.75 12.25l2.25 2.25L15.5 10" />
        </>
      )}
      {shape === 'missed' && (
        <>
          <circle className={styles.ring} cx="12" cy="12" r="10.5" />
          <path className={styles.glyph} d="M9.5 9.5l5 5M14.5 9.5l-5 5" />
        </>
      )}
      {shape === 'unconfirmed' && <circle className={cx(styles.ring, styles.dashed)} cx="12" cy="12" r="10.5" />}
      {shape === 'skipped' && (
        <>
          <circle className={styles.soft} cx="12" cy="12" r="11" />
          <path className={styles.glyph} d="M15.75 13.5A4.5 4.5 0 0 1 10.5 8.25a4.5 4.5 0 1 0 5.25 5.25z" />
        </>
      )}
      {shape === 'paused' && <circle className={styles.soft} cx="12" cy="12" r="11" />}
      {(shape === 'blank' || shape === 'future') && <circle className={styles.dot} cx="12" cy="12" r="1.75" />}
    </svg>
  );
}

/** Sets or clears one past day. Choosing what is already recorded changes nothing, so a "làm nhiều
 *  hơn" day keeps its size when "Đã làm" is picked again. */
function DayMenu(props: { habitId: string; date: string; title: string; onClose: () => void }) {
  const { habitId, date, title, onClose } = props;
  const current = useData().checkIns[checkInKey(habitId, date)];
  const m = vi.habit.calendar.menu;

  const pick = (status: 'done' | 'skipped' | 'missed' | 'clear') => {
    if (status === 'clear') {
      attempt(() => apply(clearDay, { habitId, date }));
    } else if (current?.status !== status) {
      attempt(() =>
        apply(logDay, status === 'done' ? { habitId, date, status, size: 'twoMinute' } : { habitId, date, status }),
      );
    }
    onClose();
  };

  return (
    <Dialog
      open
      title={title}
      onClose={onClose}
      actions={[
        { label: m.done, onClick: () => pick('done'), variant: 'text' },
        { label: m.skipped, onClick: () => pick('skipped'), variant: 'text' },
        { label: m.missed, onClick: () => pick('missed'), variant: 'text' },
        { label: m.clear, onClick: () => pick('clear'), variant: 'text' },
        { label: vi.common.cancel, onClick: onClose, variant: 'text' },
      ]}
    />
  );
}
