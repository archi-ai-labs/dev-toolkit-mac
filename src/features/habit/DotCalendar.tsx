import { useId, useMemo, useState } from 'react';
import { formatDateShort, weekdayShort } from '../../copy/format';
import { vi } from '../../copy/vi';
import { clearDay, logDay } from '../../domain/commands';
import { calendarCells, checkInKey } from '../../domain/rhythm';
import { isScheduled } from '../../domain/schedule';
import type { CalendarCell, Habit, Weekday } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { cx } from '../../ui/cx';
import { Dialog } from '../../ui/Overlay';
import { attempt } from './actions';
import styles from './DotCalendar.module.css';
import common from './habit.module.css';

const WEEKS = 5;
const MONDAY_FIRST: readonly Weekday[] = [1, 2, 3, 4, 5, 6, 0];

/** Shape is the signal (SPEC §4 T1b calendar table); colour never carries meaning on its own. */
type Shape = 'done' | 'more' | 'missed' | 'unconfirmed' | 'skipped' | 'blank';

function shapeOf(cell: CalendarCell): Shape {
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
      return 'blank';
  }
}

/** "Thứ Ba 21/10: đã làm". A blank today reads "chưa ghi" when it is due, since nothing is decided yet. */
function cellLabel(cell: CalendarCell, shape: Shape, dueToday: boolean): string {
  const c = vi.habit.calendar;
  const word =
    shape === 'blank' ? (cell.isToday && dueToday ? c.words.unconfirmed : c.words.notScheduled) : c.words[shape];
  const day = formatDateShort(cell.date);
  return cell.isToday ? c.cellToday(day, word) : c.cell(day, word);
}

/** 5 weeks, Monday first, ending with the week containing today. Days within isLoggable are 44px
 *  buttons that open a small menu: Đã làm / Nghỉ có lý do / Không làm / Chưa ghi. */
export function DotCalendar({ habit }: { habit: Habit }) {
  const data = useData();
  const { today } = useToday();
  const headingId = useId();
  const [menuFor, setMenuFor] = useState<{ date: string; label: string } | null>(null);
  const { backfillDays } = data.settings;

  const weeks = useMemo(() => {
    const cells = calendarCells(habit, data.checkIns, today, backfillDays, WEEKS);
    return Array.from({ length: WEEKS }, (_, i) => cells.slice(i * 7, i * 7 + 7));
  }, [habit, data.checkIns, today, backfillDays]);
  const dueToday = isScheduled(habit, today);

  return (
    <section className={common.section}>
      <h3 id={headingId} className={common.heading}>
        {vi.habit.calendar.heading}
      </h3>
      <table className={styles.table} aria-labelledby={headingId}>
        <thead>
          <tr>
            {MONDAY_FIRST.map((w) => (
              <th key={w} scope="col" className={styles.weekday}>
                {weekdayShort(w)}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {weeks.map((week) => (
            <tr key={week[0]?.date}>
              {week.map((cell) => (
                <td key={cell.date} className={styles.cell}>
                  {cell.isFuture ? null : (
                    <Day cell={cell} dueToday={dueToday} onOpen={(label) => setMenuFor({ date: cell.date, label })} />
                  )}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      {menuFor ? (
        <DayMenu habitId={habit.id} date={menuFor.date} title={menuFor.label} onClose={() => setMenuFor(null)} />
      ) : null}
    </section>
  );
}

function Day({ cell, dueToday, onOpen }: { cell: CalendarCell; dueToday: boolean; onOpen: (label: string) => void }) {
  const shape = shapeOf(cell);
  const label = cellLabel(cell, shape, dueToday);
  const className = cx(styles.day, cell.isToday && styles.today);
  const mark = <Mark shape={shape} />;
  if (!cell.loggable) {
    return (
      <span role="img" aria-label={label} className={className} data-shape={shape}>
        {mark}
      </span>
    );
  }
  return (
    <button type="button" aria-label={label} className={className} data-shape={shape} onClick={() => onOpen(label)}>
      {mark}
    </button>
  );
}

function Mark({ shape }: { shape: Shape }) {
  if (shape === 'blank') return null;
  return (
    <svg className={styles.mark} width="20" height="20" viewBox="0 0 20 20" aria-hidden="true" focusable="false">
      {shape === 'done' && <circle className={styles.fill} cx="10" cy="10" r="6" />}
      {shape === 'more' && (
        <>
          <circle className={styles.fill} cx="10" cy="10" r="5" />
          <circle className={styles.ringViolet} cx="10" cy="10" r="8.5" />
        </>
      )}
      {shape === 'missed' && <circle className={styles.ring} cx="10" cy="10" r="5.5" />}
      {shape === 'unconfirmed' && <circle className={cx(styles.ring, styles.dashed)} cx="10" cy="10" r="5.5" />}
      {shape === 'skipped' && <path className={styles.dash} d="M6 10h8" />}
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
