import type { CSSProperties } from 'react';
import { formatMin } from '../../copy/format';
import { vi } from '../../copy/vi';
import { shownIcon } from '../../domain/activityIcon';
import type { Id, Minute } from '../../domain/types';
import { cx } from '../../ui/cx';
import { dayShare, skyBody } from '../today/sky';
import { HabitGlyph } from './HabitGlyph';
import { spread, type HomeDay, type HomeHabit } from './homeDay';
import s from './HomeSky.module.css';

const t = vi.home;
const W = 812;
const H = 206;
const X0 = 40;
const X1 = 772;
const GAP = 50;
/** As many marks as fit side by side. */
const MOST = Math.floor((X1 - X0) / GAP) + 1;

/** The day as a low arc: its height over a place along it. */
const yAt = (x: number) => {
  const u = (x - (X0 + X1) / 2) / ((X1 - X0) / 2);
  return 168 - 86 * Math.sqrt(Math.max(0, 1 - u * u * 0.93));
};
const line = (xs: readonly number[]) => `M${xs.map((x) => `${x.toFixed(1)} ${yAt(x).toFixed(1)}`).join('L')}`;
const STEPS = Array.from({ length: 62 }, (_, i) => X0 + i * 12);
const DAY = line(STEPS);
const STARS = [[700, 24], [742, 46], [772, 20], [790, 66], [724, 78], [672, 46]] as const;

/** Those on the sky: with an hour, by the hour. When they are too many, the done ones leave first. */
function shown(day: HomeDay): (HomeHabit & { timeMin: Minute })[] {
  const timed = (list: readonly HomeHabit[]) => list.filter((h): h is HomeHabit & { timeMin: Minute } => h.timeMin !== undefined);
  const todo = timed([...day.late, ...day.upcoming]).slice(0, MOST);
  const done = timed(day.done).slice(0, MOST - todo.length);
  return [...todo, ...done];
}

/** The day at a glance: one picture from dawn to night, the way already gone in yellow up to the sun (the moon in
 *  the evening), and today's habits as buttons at their hours. Pressing one ticks it, as its row does; on a narrow
 *  page the buttons go and the rows stay. `motion` draws the way once when the page opens, then it stays still. */
export function HomeSky(props: {
  day: HomeDay;
  nowMin: Minute;
  wake: Minute | undefined;
  sleep: Minute | undefined;
  motion: boolean;
  onPress?: (h: HomeHabit) => void;
}) {
  const { day, nowMin, wake = 6 * 60, sleep = 22 * 60, motion, onPress } = props;
  const xOf = (min: Minute) => X0 + (X1 - X0) * dayShare(min, wake, sleep);
  const now = xOf(nowMin);
  const marks = shown(day).sort((a, b) => xOf(a.timeMin) - xOf(b.timeMin));
  const xs = spread(marks.map((h) => xOf(h.timeMin)), GAP, X0, X1);

  const todo = day.late.length + day.upcoming.length;
  const all = todo + day.done.length;
  const any = all + day.off.length > 0;

  return (
    <section className={cx(s.sky, motion && s.moving)} aria-label={t.skyLabel}>
      <svg className={s.art} style={{ '--now': now / W } as CSSProperties} viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" aria-hidden="true" focusable="false">
        <defs>
          <linearGradient id="home-sky" x2="1" y2="0">
            <stop offset="0" className={s.dawn} />
            <stop offset="0.2" className={s.morning} />
            <stop offset="0.55" className={s.noon} />
            <stop offset="0.8" className={s.dusk} />
            <stop offset="1" className={s.night} />
          </linearGradient>
          <radialGradient id="home-glow">
            <stop offset="0" className={s.glowIn} />
            <stop offset="1" className={s.glowOut} />
          </radialGradient>
        </defs>
        <rect width={W} height={H} fill="url(#home-sky)" />
        {STARS.map(([x, y], i) => (
          <circle key={x} className={s.star} cx={x} cy={y} r={1 + (i % 3) * 0.5} />
        ))}
        <g className={s.cloud}>
          <path d="M430 44c-8 0-14-4-14-11s6-10 13-10c2-8 10-12 18-12s16 5 18 13c8-1 14 4 14 10s-5 10-12 10z" />
          <path d="M560 72c-6 0-10-3-10-8s4-8 9-8c2-6 7-9 13-9s11 4 13 10c6-1 10 3 10 7s-4 8-9 8z" />
        </g>
        <path className={s.hillFar} d="M0 150C70 118 150 128 230 146S390 118 480 134S690 116 812 140V206H0z" />
        <path className={s.way} d={DAY} />
        <path className={s.gone} d={line([...STEPS.filter((x) => x < now), now])} pathLength={1} />
        <g className={cx(s.body, skyBody(nowMin) === 'moon' && s.moon)}>
          <circle cx={now} cy={yAt(now)} r="40" fill="url(#home-glow)" />
          <circle className={s.disc} cx={now} cy={yAt(now)} r="11" />
        </g>
        <path className={s.hill} d="M0 182C120 158 210 170 330 182S600 160 812 178V206H0z" />
        <g transform="translate(288 158)">
          <path className={s.roof} d="M0 14L16 0L32 14z" />
          <path className={s.wall} d="M4 14h24v18H4z" />
          <path className={s.door} d="M13 21h7v11h-7z" />
        </g>
        <path className={s.trunk} d="M343 176h3v14h-3z" />
        <g className={s.tree}>
          <circle cx="344" cy="172" r="9" />
          <circle cx="355" cy="176" r="7" />
        </g>
      </svg>

      {any ? (
        <div className={s.say} role="status">
          <p className={s.big}>{todo > 0 ? t.left(todo) : all > 0 ? t.allDone : t.nothingDue}</p>
          {all > 0 ? <p className={s.small}>{t.doneOf(day.done.length, all)}</p> : null}
        </div>
      ) : null}

      {marks.map((h, i) => {
        const x = xs[i] ?? X0;
        const time = formatMin(h.timeMin);
        const done = h.kind === 'done';
        return (
          <button
            key={h.habit.id}
            type="button"
            className={cx(s.mark, done && s.done, h.kind === 'late' && s.late, isNext(day, h.habit.id) && s.next)}
            style={{ '--x': `${(x / W) * 100}%`, '--y': `${yAt(x)}px` } as CSSProperties}
            aria-pressed={done}
            aria-label={t.at(time, h.action)}
            title={h.action}
            onClick={() => onPress?.(h)}
          >
            <span className={s.disk}>
              <HabitGlyph name={shownIcon({ label: h.action, icon: h.habit.icon }, h.habit.behavior)} />
              {done || h.kind === 'late' ? <span className={s.flag}>{done ? '✓' : '!'}</span> : null}
            </span>
            <span className={s.time}>{time}</span>
          </button>
        );
      })}
    </section>
  );
}

const isNext = (day: HomeDay, id: Id) => day.next === id;
