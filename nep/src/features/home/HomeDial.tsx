import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { Id, Minute } from '../../domain/types';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { dayShare, daySpan } from '../today/sky';
import { dialMarks, markRoom, spread, type DialMark, type HomeDay, type HomeHabit } from './homeDay';
import s from './HomeDial.module.css';

const t = vi.home;
const SIZE = 300;
const MID = SIZE / 2;
const DAY = 24 * 60;
/** The circle the habits stand on. */
const RING = 108;

/** A clock time on the 24-hour dial: noon at the top, midnight at the foot, clockwise. */
function at(min: Minute, r: number): [number, number] {
  const a = (min / DAY) * 2 * Math.PI + Math.PI;
  return [MID + r * Math.sin(a), MID - r * Math.cos(a)];
}
const p = (min: Minute, r: number) => at(min, r).map((n) => n.toFixed(2)).join(' ');
const arc = (from: Minute, span: number) =>
  `M${p(from, RING)}A${RING} ${RING} 0 ${span > DAY / 2 ? 1 : 0} 1 ${p(from + Math.min(span, DAY - 1), RING)}`;

const ticks = (every: number, inner: number, skip = 0) =>
  Array.from({ length: DAY / every }, (_, i) => i * every)
    .filter((m) => !skip || m % skip !== 0)
    .map((m) => `M${p(m, 133)}L${p(m, inner)}`)
    .join('');
const HOURS = ticks(60, 126);
const QUARTERS = ticks(15, 129.5, 60);
const NUMERALS = [0, 6, 12, 18].map((h) => ({ h, xy: at(h * 60, 86) }));
const place = ([x, y]: [number, number]) => ({ '--x': `${(x / SIZE) * 100}%`, '--y': `${(y / SIZE) * 100}%` }) as CSSProperties;
/** The middle of the hour now, written just outside the rim at the end of its hand: 36 by 14, never over the rim. */
function beside(min: Minute): [number, number] {
  const a = (min / DAY) * 2 * Math.PI;
  return at(min, 142 + 18 * Math.abs(Math.sin(a)) + 7 * Math.abs(Math.cos(a)));
}
const TURNS = Array.from({ length: 48 }, (_, i) => i * 3.75);

/** The day at a glance: an engraved 24-hour dial, a gold hand at the time now, the waking day gone so far in gold, and
 *  today's habits as buttons at their hours. Pressing one ticks it, as its row does; three and more in one hour are a
 *  number that opens them. The hour now is written at the end of the hand, how many are left in the middle, the next
 *  one under the dial. `motion` draws the gold once when the page opens, then it stays still. */
export function HomeDial(props: {
  day: HomeDay;
  nowMin: Minute;
  wake: Minute | undefined;
  sleep: Minute | undefined;
  dayStart: Minute;
  motion: boolean;
  onPress?: (h: HomeHabit) => void;
}) {
  const { day, nowMin, wake = 6 * 60, sleep = 22 * 60, dayStart, motion, onPress } = props;
  const marks = dialMarks(day, dayStart);
  const rooms = marks.map(markRoom);
  // The last keeps clear of the first, a day later.
  const places = spread(marks.map((m) => m.at), rooms, 0, DAY - ((rooms[0] ?? 0) + (rooms.at(-1) ?? 0)) / 2);
  const [open, setOpen] = useState<Open | null>(null);

  const span = daySpan(wake, sleep);
  const gone = span * dayShare(nowMin, wake, sleep);
  const todo = day.late.length + day.upcoming.length;
  const all = todo + day.done.length;
  const any = all + day.off.length > 0;
  const next = day.upcoming.find((h) => h.habit.id === day.next);

  return (
    <section className={cx(s.side, motion && s.moving)} aria-label={t.dialLabel}>
      <div className={s.dial}>
        <svg className={s.art} viewBox={`0 0 ${SIZE} ${SIZE}`} aria-hidden="true" focusable="false">
          <defs>
            <radialGradient id="dial-face" cx=".38" cy=".26" r=".85">
              <stop className={s.top} />
              <stop offset="1" className={s.foot} />
            </radialGradient>
            <linearGradient id="dial-rim" x2="1" y2="1">
              <stop className={s.lit} />
              <stop offset=".5" className={s.dim} />
              <stop offset="1" className={s.half} />
            </linearGradient>
          </defs>
          <circle className={s.face} cx={MID} cy={MID} r="138" fill="url(#dial-face)" />
          <circle cx={MID} cy={MID} r="137.5" fill="none" stroke="url(#dial-rim)" />
          <g className={s.engraved}>
            {TURNS.map((a) => (
              <ellipse key={a} cx={MID} cy={MID} rx="77" ry="52" transform={`rotate(${a} ${MID} ${MID})`} />
            ))}
          </g>
          <circle className={s.inner} cx={MID} cy={MID} r="80" />
          <path className={s.quarters} d={QUARTERS} />
          <path className={s.hours} d={HOURS} />
          {/* The hand would stand on a numeral of about its own hour, and the hour now is written at its end. */}
          {NUMERALS.filter((n) => !any || Math.abs(((nowMin - n.h * 60 + DAY * 1.5) % DAY) - DAY / 2) > 25).map(({ h, xy: [x, y] }) => (
            <text key={h} className={s.numeral} x={x} y={y + 4}>
              {h}
            </text>
          ))}
          {gone < span ? <path className={s.ahead} d={arc(wake + gone, span - gone)} /> : null}
          {gone > 0 ? <path className={s.gone} d={arc(wake, gone)} pathLength={1} /> : null}
          <g className={s.hand}>
            <path d={`M${p(nowMin, 82)}L${p(nowMin, 134)}`} />
            <circle cx={at(nowMin, 82)[0]} cy={at(nowMin, 82)[1]} r="3" />
          </g>
        </svg>

        {any ? (
          <div role="status" className="visually-hidden">
            <p>{todo > 0 ? t.left(todo) : all > 0 ? t.allDone : t.nothingDue}</p>
            {all > 0 ? <p>{t.doneOf(day.done.length, all)}</p> : null}
          </div>
        ) : null}
        <div className={s.middle} aria-hidden="true">
          {todo > 0 ? (
            <>
              <span className={s.number}>{todo}</span>
              <span>{t.leftWord}</span>
            </>
          ) : all > 0 ? (
            <svg className={s.finished} width="44" height="44" viewBox="0 0 12 12" aria-hidden="true" focusable="false">
              <path d="M2.5 6.5L5 9l4.5-5.5" />
            </svg>
          ) : (
            <span className={s.clock}>{formatMin(nowMin)}</span>
          )}
        </div>

        {any ? (
          <time className={s.now} dateTime={formatMin(nowMin)} style={place(beside(nowMin))}>
            <span className="visually-hidden">{t.now(formatMin(nowMin))}</span>
            <span aria-hidden="true">{formatMin(nowMin)}</span>
          </time>
        ) : null}

        {marks.map((m, i) => {
          const many = m.habits.length > 1;
          const h = m.habits[0]!;
          const xy = at((places[i] ?? m.at) + dayStart, many ? RING + 4 : RING);
          const ids = m.habits.map((x) => x.habit.id);
          if (many) {
            const name = manyName(m);
            const isOpen = open !== null && open.ids[0] === ids[0];
            return (
              <button
                key={`${m.kind} ${h.habit.id}`}
                type="button"
                className={cx(s.mark, s.many, m.kind === 'done' && s.done, m.kind === 'late' && s.late)}
                style={place(xy)}
                data-marks={ids.join(' ')}
                aria-expanded={isOpen}
                aria-label={name}
                title={name}
                onClick={() => setOpen(isOpen ? null : { ids, xy, name })}
              >
                {m.kind === 'late' ? <span>!</span> : m.kind === 'done' ? <span>✓</span> : null}
                {m.habits.length}
              </button>
            );
          }
          const name = t.at(formatMin(h.timeMin), h.action);
          const done = m.kind === 'done';
          return (
            <button
              key={h.habit.id}
              type="button"
              className={cx(s.mark, done && s.done, m.kind === 'late' && s.late, m.kind === 'next' && s.next)}
              style={place(xy)}
              data-marks={h.habit.id}
              aria-pressed={done}
              aria-label={name}
              title={name}
              onClick={() => onPress?.(h)}
            >
              <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true" focusable="false">
                <circle className={s.ring} cx="9" cy="9" r="8" />
                {done ? <path d="M5.8 9.3L8 11.6l4-4.8" /> : m.kind === 'late' ? <path d="M9 5.5v4M9 12.3v.01" /> : null}
                {m.kind === 'next' ? <circle className={s.dot} cx="9" cy="9" r="3" /> : null}
              </svg>
            </button>
          );
        })}

        {open ? <ManyList open={open} day={day} onPress={onPress} onClose={() => setOpen(null)} /> : null}
      </div>

      {any && todo === 0 ? <p className={s.under} aria-hidden="true">{all > 0 ? t.allDone : t.nothingDue}</p> : null}
      {next?.timeMin !== undefined ? (
        <p className={s.under}>
          <span className={s.lead}>{t.next}</span> <span className={s.hour}>{formatMin(next.timeMin)}</span> <span>{next.action}</span>
        </p>
      ) : null}
    </section>
  );
}

const manyName = (m: DialMark) =>
  t.many(m.habits.length, m.kind === 'next' ? 'upcoming' : m.kind, formatMin(m.habits[0]!.timeMin), formatMin(m.habits.at(-1)!.timeMin));

interface Open {
  ids: Id[];
  xy: [number, number];
  name: string;
}

/** What a number on the dial holds, each a tick. It keeps the habits it opened with, so one just ticked stays there with
 *  its ✓ while the dial behind it changes. Esc, a press elsewhere or leaving it by Tab closes it. */
function ManyList(props: { open: Open; day: HomeDay; onPress?: (h: HomeHabit) => void; onClose: () => void }) {
  const { open, day, onPress, onClose } = props;
  const ref = useRef<HTMLUListElement>(null);
  const all = [...day.late, ...day.upcoming, ...day.done, ...day.off];
  const habits = open.ids.flatMap((id) => all.find((h) => h.habit.id === id) ?? []);
  const close = useRef(onClose);
  useEffect(() => {
    close.current = onClose;
  });
  useEffect(() => {
    ref.current?.querySelector('button')?.focus({ preventScroll: true });
    const away = (e: PointerEvent) => {
      const el = e.target as Element;
      // Its own number closes it by itself.
      if (!ref.current?.contains(el) && !el.closest('[aria-expanded="true"][data-marks]')) close.current();
    };
    document.addEventListener('pointerdown', away);
    return () => document.removeEventListener('pointerdown', away);
  }, [open]);
  const back = () => {
    const mark = [...(ref.current?.parentElement?.querySelectorAll<HTMLElement>('[data-marks]') ?? [])].find((m) =>
      open.ids.some((id) => m.dataset.marks?.split(' ').includes(id)),
    );
    onClose();
    mark?.focus({ preventScroll: true });
  };
  return (
    <ul
      ref={ref}
      className={s.list}
      style={place(open.xy)}
      aria-label={open.name}
      onKeyDown={(e) => {
        if (e.key !== 'Escape') return;
        e.preventDefault();
        e.stopPropagation();
        back();
      }}
      onBlur={(e) => {
        const to = e.relatedTarget as Element | null;
        if (to && !e.currentTarget.contains(to) && !to.closest('[aria-expanded="true"][data-marks]')) onClose();
      }}
    >
      {habits.map((h) => (
        <li key={h.habit.id}>
          <button type="button" className={s.item} aria-pressed={h.kind === 'done'} onClick={() => onPress?.(h)}>
            <span className={s.itemHour}>{h.timeMin === undefined ? null : formatMin(h.timeMin)}</span>
            <span className={s.itemName}>{h.action}</span>
            <span className={s.itemTick}>
              <Icon name="check" size={16} />
            </span>
          </button>
        </li>
      ))}
    </ul>
  );
}
