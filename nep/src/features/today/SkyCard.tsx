import type { CSSProperties, ReactNode } from 'react';
import { vi } from '../../copy/vi';
import type { Minute, TimelineItem } from '../../domain/types';
import { cx } from '../../ui/cx';
import { dayShare, onArc, skyBody, skyColor } from './sky';
import styles from './SkyCard.module.css';

const W = 268;
const H = 150;
const ARC = { x0: 22, x1: W - 22, y0: 122, rise: 50 };
const DAY = `M${ARC.x0} ${ARC.y0}A${(ARC.x1 - ARC.x0) / 2} ${ARC.rise} 0 0 1 ${ARC.x1} ${ARC.y0}`;
const STARS = [
  [190, 20, 1.4],
  [176, 38, 1],
  [226, 16, 1.6],
  [252, 24, 1.1],
  [150, 46, 1],
  [72, 62, 1.2],
] as const;
const RAYS = Array.from({ length: 8 }, (_, i) => i * 45);

/** The day at a glance, beside the timeline: the sky of this hour over the hills, the day as one arc from
 *  waking up to going to bed, the sun or the moon where the clock is on it, and a dot for each of today's
 *  habits at its hour, filled once done. `children` (the date, the now button) sit on the sky. The drawing is
 *  decorative: the rows say the same. `motion` lets it move once when it appears, then it stays still. */
export function SkyCard(props: {
  nowMin: Minute;
  wake: Minute | undefined;
  sleep: Minute | undefined;
  items: readonly TimelineItem[];
  motion: boolean;
  children: ReactNode;
}) {
  const { nowMin, wake = 6 * 60, sleep = 22 * 60, items, motion, children } = props;
  const habits = items.filter((it) => it.kind === 'habit');
  const counted = habits.filter((it) => ['pending', 'done', 'skipped'].includes(it.stats.today));
  const done = counted.filter((it) => it.stats.today === 'done').length;
  const at = onArc(dayShare(nowMin, wake, sleep), ARC);
  const body = skyBody(nowMin);
  const night = body === 'moon';

  return (
    <section className={cx(styles.card, motion && styles.moving)} style={{ '--sky-now': skyColor(nowMin) } as CSSProperties}>
      <svg className={styles.art} viewBox={`0 0 ${W} ${H}`} aria-hidden="true" focusable="false">
        {night ? (
          STARS.map(([x, y, r], i) => (
            <circle key={x} className={styles.star} style={{ animationDelay: `${i * 160}ms` }} cx={x} cy={y} r={r} />
          ))
        ) : (
          <g className={styles.cloud}>
            <path d="M176 38c-5 0-9-3-9-7.5s3.5-7 8-7c1.5-5 6-8 11-8 5.5 0 10 3.5 11.5 8.5 5-.5 9 2.5 9 7s-3.5 7-8 7z" />
            <path d="M92 62c-3.5 0-6-2-6-5s2.5-5 5.5-5c1-3.5 4-5.5 7.5-5.5s6.5 2.5 7.5 6c3.5-.5 6 1.5 6 4.5s-2.5 5-5.5 5z" />
          </g>
        )}
        <path className={styles.hillFar} d={`M0 118C48 100 92 104 140 114S226 116 ${W} 100V${H}H0Z`} />
        <path className={styles.arc} d={DAY} />
        <path className={styles.arcGone} d={DAY} pathLength={1} style={{ strokeDasharray: `${dayShareOfPath(at)} 2` }} />
        {habits.map((it) => {
          const t = it.timeMin;
          if (t === undefined) return null;
          const p = onArc(dayShare(t, wake, sleep), ARC);
          return (
            <circle
              key={it.habit.id}
              className={cx(styles.habit, it.stats.today === 'done' && styles.habitDone)}
              cx={p.x}
              cy={p.y}
              r="3.5"
            />
          );
        })}
        <g transform={`translate(${at.x} ${at.y})`}>
          <g className={styles.body}>
            {night ? (
              <>
                <circle r="13" className={styles.halo} />
                <path className={styles.moon} d="M-2-8A8.2 8.2 0 1 0 8 2 6.4 6.4 0 0 1-2-8Z" />
              </>
            ) : (
              <>
                <circle r="15" className={styles.halo} />
                <circle r="8" className={styles.sun} />
                {RAYS.map((a) => (
                  <path key={a} className={styles.ray} d="M0-11.5v-3" transform={`rotate(${a})`} />
                ))}
              </>
            )}
          </g>
        </g>
        <path className={styles.hill} d={`M0 134C52 120 104 126 150 134S232 138 ${W} 124V${H}H0Z`} />
        <g className={styles.house}>
          <path className={styles.roof} d="M29 122L42 111L55 122Z" />
          <path className={styles.wall} d="M32 122h20v13H32z" />
          <path className={night ? styles.lit : styles.window} d="M38.5 125h7v6h-7z" />
        </g>
      </svg>
      <div className={styles.words}>
        {children}
        {counted.length > 0 ? <p className={styles.count}>{vi.today.doneOf(done, counted.length)}</p> : null}
      </div>
    </section>
  );
}

/** How much of the arc's length lies left of a point on it. The arc is close enough to a circle's for the
 *  share of its angle to stand for the share of its length. */
function dayShareOfPath(p: { x: number }): number {
  const c = (p.x - (ARC.x0 + ARC.x1) / 2) / ((ARC.x1 - ARC.x0) / 2);
  return 1 - Math.acos(Math.min(1, Math.max(-1, c))) / Math.PI;
}
