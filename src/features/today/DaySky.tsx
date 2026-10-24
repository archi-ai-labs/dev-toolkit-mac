import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties } from 'react';
import type { Minute } from '../../domain/types';
import { prefersReducedMotion } from '../../platform/env';
import { cx } from '../../ui/cx';
import styles from './DaySky.module.css';
import {
  atY,
  celestial,
  daySpan,
  SKY_FADE_PX,
  skyBackground,
  skyParticles,
  skyPoints,
  sunColor,
  type SkyParticle,
  type SkyPoint,
} from './sky';

/** Where a row's node sits under its top edge (the label's first line). */
const NODE_Y = 22;
/** The moment the arc shows is the one at this height of the viewport: where Ngày puts the next habit. */
const FOCUS_FRACTION = 0.4;
/** Things in the sky move for this long after the screen opens or scrolls, then rest (WCAG 2.2.2). */
const LIVE_MS = 5000;
/** The arc: a half circle on the right edge, centre (CX, CY), radius R, in a 40 x 72 box. */
const CX = 40;
const CY = 36;
const R = 22;
const RAYS = Array.from({ length: 8 }, (_, i) => (i * Math.PI) / 4);
const ARC = `M${CX} ${CY - R} A${R} ${R} 0 0 0 ${CX} ${CY + R}`;

/** Ngày's sky behind the timeline (SPEC §4 T1 "Sky"): the colours of the day from waking up to going to
 *  bed, the past part veiled down to the now line, a few things moving in each part of the day, and the
 *  sun, then the moon, on a half circle at the right edge, showing the hour being looked at. Purely
 *  decorative: aria-hidden, no pointer events; the sky under the rows, the arc over them in the margin.
 *  Rendered as the first child of the screen, whose rows it finds by [data-time]; `version` repaints
 *  when the day's rows change. */
export function DaySky(props: { wake: Minute | undefined; sleep: Minute | undefined; version: unknown }) {
  const { wake, sleep, version } = props;
  const skyRef = useRef<HTMLDivElement>(null);
  const veilRef = useRef<HTMLDivElement>(null);
  const arcRef = useRef<SVGSVGElement>(null);
  const day = useRef<{ points: SkyPoint[]; wake: Minute; span: number } | null>(null);
  const [particles, setParticles] = useState<SkyParticle[]>([]);
  const [shown, setShown] = useState(false);

  useLayoutEffect(() => {
    // The screen through the sky's own parent: the screen's ref is not attached yet when a child's
    // layout effect first runs, and a sky that skipped its first paint stayed blank until a resize.
    const sky = skyRef.current;
    const screen = sky?.parentElement;
    if (!screen || !sky) return;
    const paint = () => {
      const rows = wake === undefined || sleep === undefined ? [] : measureRows(screen);
      if (wake === undefined || sleep === undefined || rows.length < 2) {
        day.current = null;
        sky.style.background = '';
        setShown(false);
        setParticles((prev) => (prev.length === 0 ? prev : []));
        return;
      }
      const span = daySpan(wake, sleep);
      const points = skyPoints(rows, wake, span);
      day.current = { points, wake, span };
      sky.style.background = skyBackground(points, wake, span);
      paintVeil(screen, veilRef.current, points);
      const next = skyParticles(points, wake, span);
      setParticles((prev) => (sameParticles(prev, next) ? prev : next));
      setShown(true);
      placeArc(screen, arcRef.current, day.current);
    };
    paint();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(paint);
    observer.observe(screen);
    return () => observer.disconnect();
  }, [wake, sleep, version]);

  // The arc mounts once the sky has rows: place the sun on it before the first paint.
  useLayoutEffect(() => {
    const screen = skyRef.current?.parentElement;
    if (shown && screen) placeArc(screen, arcRef.current, day.current);
  }, [shown]);

  // The arc follows the scroll; the sky's things move for LIVE_MS after each scroll.
  useEffect(() => {
    const screen = skyRef.current?.parentElement;
    if (!screen) return;
    const still = prefersReducedMotion();
    let frame = 0;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const liven = () => {
      if (still) return;
      screen.style.setProperty('--sky-play', 'running');
      clearTimeout(timer);
      timer = setTimeout(() => screen.style.setProperty('--sky-play', 'paused'), LIVE_MS);
    };
    const onScroll = () => {
      liven();
      if (frame) return;
      frame = requestAnimationFrame(() => {
        frame = 0;
        placeArc(screen, arcRef.current, day.current);
      });
    };
    liven();
    window.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', onScroll);
    return () => {
      window.removeEventListener('scroll', onScroll);
      window.removeEventListener('resize', onScroll);
      cancelAnimationFrame(frame);
      clearTimeout(timer);
      screen.style.removeProperty('--sky-play');
    };
  }, []);

  return (
    <>
      <div ref={skyRef} className={styles.sky} aria-hidden="true">
        {particles.map((p) => (
          <span
            key={`${p.kind}${p.n}`}
            className={cx(styles.thing, styles[p.kind])}
            style={{ left: `${p.x}%`, top: p.y, '--n': p.n } as CSSProperties}
          >
            {p.kind === 'cloud' ? (
              <svg viewBox="0 0 70 26" width="70" height="26">
                <ellipse cx="35" cy="18" rx="32" ry="7" />
                <circle cx="26" cy="13" r="9" />
                <circle cx="42" cy="11" r="11" />
              </svg>
            ) : p.kind === 'bird' ? (
              <svg viewBox="0 0 18 8" width="18" height="8">
                <path d="M1 6Q5 1 9 6Q13 1 17 6" />
              </svg>
            ) : null}
          </span>
        ))}
        <div ref={veilRef} className={styles.veil} />
      </div>
      {shown ? (
        <svg ref={arcRef} className={styles.arc} viewBox="0 0 40 72" width="40" height="72" aria-hidden="true" focusable="false">
          <path className={styles.track} d={ARC} />
          <path className={styles.trail} d={ARC} pathLength={1} data-trail="" />
          <g className={styles.moon} data-moon="">
            <circle className={styles.moonHalo} r="10" />
            <path transform="translate(-9.6 -9.6) scale(0.8)" d="M19.25 14.5A7.75 7.75 0 0 1 9.5 4.75a7.75 7.75 0 1 0 9.75 9.75z" />
          </g>
          <g className={styles.sun} data-sun="">
            <circle className={styles.halo} r="11" />
            <g className={styles.rays}>
              {RAYS.map((a) => (
                <line key={a} data-angle={a} />
              ))}
            </g>
            <circle className={styles.core} r="5" data-core="" />
          </g>
        </svg>
      ) : null}
    </>
  );
}

function measureRows(screen: HTMLElement) {
  const top = screen.getBoundingClientRect().top;
  return Array.from(screen.querySelectorAll<HTMLElement>('[data-time]')).map((row) => ({
    y: row.getBoundingClientRect().top - top + NODE_Y,
    timeMin: Number(row.dataset.time),
  }));
}

/** The veil over the past: from the top of the sky down to the now line, over the whole sky when the
 *  day is over (rows marked [data-past] and no now line), else none. */
function paintVeil(screen: HTMLElement, veil: HTMLElement | null, points: readonly SkyPoint[]) {
  if (!veil) return;
  const top = (points[0]?.y ?? 0) - SKY_FADE_PX;
  const now = screen.querySelector<HTMLElement>('[data-now]');
  let bottom = top;
  if (now) {
    const r = now.getBoundingClientRect();
    bottom = r.top + r.height / 2 - screen.getBoundingClientRect().top;
  } else if (screen.querySelector('[data-past]')) {
    bottom = (points.at(-1)?.y ?? 0) + SKY_FADE_PX;
  }
  veil.style.top = `${top}px`;
  veil.style.height = `${Math.max(0, bottom - top)}px`;
}

/** Puts the sun or the moon on the arc for the moment at FOCUS_FRACTION of the viewport. */
function placeArc(screen: HTMLElement, arc: SVGSVGElement | null, day: { points: SkyPoint[]; wake: Minute; span: number } | null) {
  if (!arc || !day) return;
  const focus = window.innerHeight * FOCUS_FRACTION - screen.getBoundingClientRect().top;
  const { body, t, fade } = celestial(atY(day.points, focus), day.wake, day.span);
  const x = CX - R * Math.sin(Math.PI * t);
  const y = CY - R * Math.cos(Math.PI * t);
  const sun = arc.querySelector<SVGGElement>('[data-sun]');
  const moon = arc.querySelector<SVGGElement>('[data-moon]');
  const trail = arc.querySelector<SVGPathElement>('[data-trail]');
  arc.style.setProperty('--body', body === 'sun' ? sunColor(t) : 'var(--moon)');
  trail?.setAttribute('stroke-dasharray', `${t.toFixed(3)} 1`);
  for (const [g, on] of [
    [sun, body === 'sun'],
    [moon, body === 'moon'],
  ] as const) {
    g?.setAttribute('transform', `translate(${x.toFixed(1)} ${y.toFixed(1)})`);
    g?.setAttribute('opacity', on ? fade.toFixed(2) : '0');
  }
  if (body !== 'sun' || !sun) return;
  // High at noon: small and bright with long rays; low at either end: larger, rays short.
  const high = Math.sin(Math.PI * t);
  sun.querySelector('[data-core]')?.setAttribute('r', (4.5 + 2.5 * (1 - high)).toFixed(1));
  const length = 1.5 + 3 * high;
  for (const line of sun.querySelectorAll<SVGLineElement>('line')) {
    const a = Number(line.dataset.angle);
    line.setAttribute('x1', (Math.cos(a) * 8).toFixed(1));
    line.setAttribute('y1', (Math.sin(a) * 8).toFixed(1));
    line.setAttribute('x2', (Math.cos(a) * (8 + length)).toFixed(1));
    line.setAttribute('y2', (Math.sin(a) * (8 + length)).toFixed(1));
  }
}

function sameParticles(a: readonly SkyParticle[], b: readonly SkyParticle[]): boolean {
  return a.length === b.length && a.every((p, i) => p.kind === b[i]?.kind && p.x === b[i]?.x && p.y === b[i]?.y);
}
