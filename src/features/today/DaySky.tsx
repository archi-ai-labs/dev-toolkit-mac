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

/** Where a row's node sits under its content's top edge (the label's first line). The gap above a row
 *  is its top padding, so it is added per row. */
const NODE_Y = 22;
/** The moment the arc shows is the one at this height of the viewport: where Ngày puts the next habit. */
const FOCUS_FRACTION = 0.4;
/** The clouds move at this share of the scroll more slowly than the rows, up to PARALLAX_MAX px. */
const PARALLAX = 0.18;
const PARALLAX_MAX = 60;
/** The arc: a half circle on the right edge, centre (CX, CY), radius R, in a 40 x 72 box. */
const CX = 40;
const CY = 36;
const R = 22;
const RAYS = Array.from({ length: 8 }, (_, i) => (i * Math.PI) / 4);
const ARC = `M${CX} ${CY - R} A${R} ${R} 0 0 0 ${CX} ${CY + R}`;
const CLOUD =
  'M15 33c-6.5 0-11.5-4-11.5-9.4 0-5 4.2-9 9.7-9.2C14.4 8 20 3.5 26.8 3.5c5.6 0 10.3 3 12.3 7.5 1.6-.9 3.4-1.4 5.4-1.4 5.2 0 9.4 3.4 10.5 8 1.1-.3 2.2-.5 3.4-.5 6.1 0 10.9 4.4 10.9 9.6 0 4.6-3.9 8.3-9 8.3z';
const CLOUD_SCALE = [1, 0.72, 0.88, 0.8];
const SPARKLE = 'M5 0C5.3 3.4 6.6 4.7 10 5 6.6 5.3 5.3 6.6 5 10 4.7 6.6 3.4 5.3 0 5 3.4 4.7 4.7 3.4 5 0Z';
/** Three birds in a loose V: each one's offset in the flock. */
const FLOCK = [
  [0, 0],
  [26, 10],
  [14, -12],
] as const;

interface Scene {
  things: SkyParticle[];
  /** The waking-up and going-to-bed rows' y: the rays sit by the first, the hills under the last. */
  top: number;
  bottom: number;
}

/** Ngày's sky behind the timeline (SPEC §4 T1 "Sky"): the colours of the day from waking up to going to
 *  bed, a scene for each part of the day (the sun's bloom and mist at dawn, clouds by day, a flock at sunset,
 *  fireflies at dusk, stars and a shooting star at night, hills under going to bed), the past part
 *  veiled down to the now line, and the sun, then the moon, on a half circle at the right edge,
 *  showing the hour being looked at. Purely decorative: aria-hidden, no pointer events; the sky under
 *  the rows, the arc over them in the margin. The scene moves while `motion` is on (Cài đặt, "Cảnh
 *  chuyển động") and never under reduced motion. Rendered as the first child of the screen, whose rows
 *  it finds by [data-time]; `version` repaints when the day's rows change. */
export function DaySky(props: { wake: Minute | undefined; sleep: Minute | undefined; motion: boolean; version: unknown }) {
  const { wake, sleep, motion, version } = props;
  const skyRef = useRef<HTMLDivElement>(null);
  const farRef = useRef<HTMLDivElement>(null);
  const veilRef = useRef<HTMLDivElement>(null);
  const arcRef = useRef<SVGSVGElement>(null);
  const day = useRef<{ points: SkyPoint[]; wake: Minute; span: number; cloudsAt?: number } | null>(null);
  const moving = useRef(false);
  const [scene, setScene] = useState<Scene | null>(null);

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
        setScene(null);
        return;
      }
      const span = daySpan(wake, sleep);
      const points = skyPoints(rows, wake, span);
      const things = skyParticles(points, wake, span);
      const clouds = things.filter((t) => t.kind === 'cloud');
      const cloudsAt = clouds.length > 0 ? clouds.reduce((sum, t) => sum + t.y, 0) / clouds.length : undefined;
      day.current = { points, wake, span, cloudsAt };
      sky.style.background = skyBackground(points, wake, span);
      paintVeil(screen, veilRef.current, points);
      const next: Scene = { things, top: points[0]?.y ?? 0, bottom: points.at(-1)?.y ?? 0 };
      setScene((prev) => (prev && sameScene(prev, next) ? prev : next));
      placeArc(screen, arcRef.current, day.current);
      placeClouds(screen, farRef.current, day.current, moving.current);
    };
    paint();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(paint);
    observer.observe(screen);
    return () => observer.disconnect();
  }, [wake, sleep, version]);

  // The arc mounts once the sky has rows: place the sun on it before the first paint.
  const shown = scene !== null;
  useLayoutEffect(() => {
    const screen = skyRef.current?.parentElement;
    if (shown && screen) placeArc(screen, arcRef.current, day.current);
  }, [shown]);

  // The scene moves while the setting is on, never under reduced motion; its things pause in place.
  useEffect(() => {
    const screen = skyRef.current?.parentElement;
    if (!screen) return;
    moving.current = motion && !prefersReducedMotion();
    screen.style.setProperty('--sky-play', moving.current ? 'running' : 'paused');
    placeClouds(screen, farRef.current, day.current, moving.current);
    return () => {
      screen.style.removeProperty('--sky-play');
    };
  }, [motion]);

  // The arc and the clouds follow the scroll.
  useEffect(() => {
    const screen = skyRef.current?.parentElement;
    if (!screen) return;
    let frame = 0;
    const onScroll = () => {
      if (frame) return;
      frame = requestAnimationFrame(() => {
        frame = 0;
        placeArc(screen, arcRef.current, day.current);
        placeClouds(screen, farRef.current, day.current, moving.current);
      });
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', onScroll);
    return () => {
      window.removeEventListener('scroll', onScroll);
      window.removeEventListener('resize', onScroll);
      cancelAnimationFrame(frame);
    };
  }, []);

  const things = scene?.things ?? [];
  return (
    <>
      <div ref={skyRef} className={styles.sky} aria-hidden="true">
        {scene ? (
          // Dawn: the sun's warm bloom by the first row, breathing, with a small glare at its heart
          // (2026-10-24: drawn rays looked fake, as stripes and as beams).
          <div className={styles.bloom} style={{ top: scene.top }}>
            <span className={styles.glare} />
          </div>
        ) : null}
        {things.filter((t) => t.kind !== 'cloud').map(renderThing)}
        <div ref={farRef} className={styles.far}>
          {things.filter((t) => t.kind === 'cloud').map(renderThing)}
        </div>
        {scene ? (
          <svg className={styles.hills} style={{ top: scene.bottom + 40 }} viewBox="0 0 320 120" preserveAspectRatio="none">
            <path className={styles.hill} d="M0 50Q50 18 105 40T205 34T320 30V120H0Z" />
            <path className={styles.hill2} d="M0 80Q70 52 135 70T255 62T320 66V120H0Z" />
          </svg>
        ) : null}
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

/** One thing in the sky. Clouds and the flock cross the whole width, so they take no x. */
function renderThing(t: SkyParticle) {
  const key = `${t.kind}${t.n}`;
  const at = { left: `${t.x}%`, top: t.y, '--n': t.n } as CSSProperties;
  switch (t.kind) {
    case 'cloud': {
      const k = CLOUD_SCALE[t.n % CLOUD_SCALE.length] as number;
      return (
        <span key={key} className={cx(styles.thing, styles.cloud)} style={{ top: t.y - 14, '--n': t.n } as CSSProperties}>
          <svg viewBox="0 0 76 36" width={Math.round(76 * k)} height={Math.round(36 * k)}>
            <path d={CLOUD} />
          </svg>
        </span>
      );
    }
    case 'flock':
      return (
        <span key={key} className={cx(styles.thing, styles.flock)} style={{ top: t.y - 10, '--n': t.n } as CSSProperties}>
          {FLOCK.map(([x, y]) => (
            <svg key={x} className={styles.bird} style={{ left: x, top: y }} viewBox="0 0 22 12" width="22" height="12">
              <path className={styles.wingLeft} d="M11 7Q7 2 2 4" />
              <path className={styles.wingRight} d="M11 7Q15 2 20 4" />
            </svg>
          ))}
        </span>
      );
    case 'star': {
      const size = 7 + (t.n % 3) * 2;
      return (
        <svg key={key} className={cx(styles.thing, styles.star)} style={at} viewBox="0 0 10 10" width={size} height={size}>
          <path d={SPARKLE} />
        </svg>
      );
    }
    case 'shooting':
      return (
        <span key={key} className={cx(styles.thing, styles.shooting)} style={{ ...at, left: '70%' }}>
          <span className={styles.streak} />
        </span>
      );
    default:
      return <span key={key} className={cx(styles.thing, styles[t.kind])} style={at} />;
  }
}

function measureRows(screen: HTMLElement) {
  const top = screen.getBoundingClientRect().top;
  return Array.from(screen.querySelectorAll<HTMLElement>('[data-time]')).map((row) => ({
    y: row.getBoundingClientRect().top - top + (parseFloat(getComputedStyle(row).paddingTop) || 0) + NODE_Y,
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

/** The clouds' layer lags the rows a little (parallax), around the clouds' middle; still when the scene
 *  does not move. */
function placeClouds(
  screen: HTMLElement,
  far: HTMLElement | null,
  day: { cloudsAt?: number } | null,
  moving: boolean,
) {
  if (!far) return;
  if (!moving || day?.cloudsAt === undefined) {
    far.style.transform = '';
    return;
  }
  const view = window.innerHeight / 2 - screen.getBoundingClientRect().top;
  const offset = Math.max(-PARALLAX_MAX, Math.min(PARALLAX_MAX, PARALLAX * (view - day.cloudsAt)));
  far.style.transform = `translateY(${offset.toFixed(1)}px)`;
}

function sameScene(a: Scene, b: Scene): boolean {
  return (
    a.top === b.top &&
    a.bottom === b.bottom &&
    a.things.length === b.things.length &&
    a.things.every((p, i) => p.kind === b.things[i]?.kind && p.x === b.things[i]?.x && p.y === b.things[i]?.y)
  );
}
