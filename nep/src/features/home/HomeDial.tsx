import type { CSSProperties } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { dayRel } from '../../domain/time';
import type { Minute } from '../../domain/types';
import { cx } from '../../ui/cx';
import { dayShare, daySpan } from '../today/sky';
import { spread, type HomeDay, type HomeHabit } from './homeDay';
import s from './HomeDial.module.css';

const t = vi.home;
const SIZE = 300;
const MID = SIZE / 2;
const DAY = 24 * 60;
/** The circle the habits stand on. */
const RING = 108;
/** The minutes that keep two marks 26 px apart on it. */
const GAP = 56;
const MOST = Math.floor(DAY / GAP);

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
const NUMERALS = [0, 6, 12, 18].map((h) => ({ h, xy: at(h * 60, 92) }));
const TURNS = Array.from({ length: 48 }, (_, i) => i * 3.75);

/** Those on the dial: with an hour, by the hour. When they are too many, the done ones leave first. */
function shown(day: HomeDay): (HomeHabit & { timeMin: Minute })[] {
  const timed = (list: readonly HomeHabit[]) => list.filter((h): h is HomeHabit & { timeMin: Minute } => h.timeMin !== undefined);
  const todo = timed([...day.late, ...day.upcoming]).slice(0, MOST);
  return [...todo, ...timed(day.done).slice(0, MOST - todo.length)];
}

/** The day at a glance: an engraved 24-hour dial, a gold hand at the time now, the waking day gone so far in gold, and
 *  today's habits as buttons at their hours. Pressing one ticks it, as its row does. How many are left stands in the
 *  middle, the next one under the dial. `motion` draws the gold once when the page opens, then it stays still. */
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
  const marks = shown(day).sort((a, b) => dayRel(a.timeMin, dayStart) - dayRel(b.timeMin, dayStart));
  const places = spread(marks.map((h) => dayRel(h.timeMin, dayStart)), GAP, 0, DAY - GAP).map((m) => m + dayStart);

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
              <ellipse key={a} cx={MID} cy={MID} rx="77" ry="47" transform={`rotate(${a} ${MID} ${MID})`} />
            ))}
          </g>
          <circle className={s.inner} cx={MID} cy={MID} r="80" />
          <path className={s.quarters} d={QUARTERS} />
          <path className={s.hours} d={HOURS} />
          {NUMERALS.map(({ h, xy: [x, y] }) => (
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

        {marks.map((h, i) => {
          const [x, y] = at(places[i] ?? h.timeMin, RING);
          const name = t.at(formatMin(h.timeMin), h.action);
          const done = h.kind === 'done';
          return (
            <button
              key={h.habit.id}
              type="button"
              className={cx(s.mark, done && s.done, h.kind === 'late' && s.late, h === next && s.next)}
              style={{ '--x': `${(x / SIZE) * 100}%`, '--y': `${(y / SIZE) * 100}%` } as CSSProperties}
              aria-pressed={done}
              aria-label={name}
              title={name}
              onClick={() => onPress?.(h)}
            >
              <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true" focusable="false">
                <circle className={s.ring} cx="9" cy="9" r="8" />
                {done ? <path d="M5.8 9.3L8 11.6l4-4.8" /> : h.kind === 'late' ? <path d="M9 5.5v4M9 12.3v.01" /> : null}
                {h === next ? <circle className={s.dot} cx="9" cy="9" r="3" /> : null}
              </svg>
            </button>
          );
        })}
      </div>

      {any && todo === 0 ? <p className={s.under} aria-hidden="true">{all > 0 ? t.allDone : t.nothingDue}</p> : null}
      {next?.timeMin !== undefined ? (
        <p className={s.under}>
          <span>{t.nextAt(formatMin(next.timeMin))}</span>
          {next.action}
        </p>
      ) : null}
    </section>
  );
}
