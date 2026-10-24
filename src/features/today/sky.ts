import type { Minute } from '../../domain/types';

// Ngày's sky (SPEC §4 T1 "Sky"). The screen behind the timeline runs from dawn at waking up to night
// at going to bed, with each colour at its hour of the clock: the sun sets around 18:00 whatever the
// user's day. Hours sit where the rows put them, so a day with many habits stretches the sky with it.
// Pure, so the placing is testable; DaySky measures the rows and paints.

/** The clock time the sun sets and the moon takes over. */
export const SUNSET_MIN: Minute = 18 * 60;

/** The sky's colours: 'wake' and 'sleep' are the bookends, numbers are clock times. */
export const SKY_STOPS: readonly { at: 'wake' | 'sleep' | Minute; color: string }[] = [
  { at: 'wake', color: 'var(--sky-dawn)' },
  { at: 8 * 60, color: 'var(--sky-morning)' },
  { at: 11 * 60, color: 'var(--sky-day)' },
  { at: 15 * 60, color: 'var(--sky-afternoon)' },
  { at: 17 * 60 + 30, color: 'var(--sky-sunset)' },
  { at: 18 * 60 + 15, color: 'var(--sky-dusk)' },
  { at: 19 * 60, color: 'var(--sky-night)' },
  { at: 'sleep', color: 'var(--sky-night)' },
];

export type SkyKind = 'mist' | 'cloud' | 'flock' | 'firefly' | 'star' | 'shooting';

/** What moves in each part of the day, as clock times or the bookends; `every` is the room each one takes (px). */
export const SKY_BANDS: readonly { kind: SkyKind; from: Minute | 'wake'; to: Minute | 'sleep'; every: number; max: number }[] = [
  { kind: 'mist', from: 'wake', to: 8 * 60, every: 70, max: 2 },
  { kind: 'cloud', from: 8 * 60 + 30, to: 16 * 60, every: 140, max: 4 },
  { kind: 'flock', from: 16 * 60 + 30, to: 18 * 60, every: 200, max: 1 },
  { kind: 'firefly', from: 18 * 60, to: 19 * 60 + 30, every: 50, max: 4 },
  { kind: 'star', from: 19 * 60, to: 'sleep', every: 30, max: 12 },
  { kind: 'shooting', from: 20 * 60, to: 'sleep', every: 400, max: 1 },
];

/** A timed entry row: how far down the screen its node is, and its time. */
export interface SkyRow {
  y: number;
  timeMin: Minute;
}

/** A row placed on the day: its y and how many minutes after waking up it is. */
export interface SkyPoint {
  y: number;
  at: number;
}

/** The waking day: minutes from waking up to going to bed (a bedtime after midnight is the same night). */
export function daySpan(wake: Minute, sleep: Minute): number {
  const span = (((sleep - wake) % 1440) + 1440) % 1440;
  return span === 0 ? 1440 : span;
}

/** Minutes after waking up for a row's time: a time before waking up is after midnight. */
export const sinceWake = (t: Minute, wake: Minute): number => (((t - wake) % 1440) + 1440) % 1440;

/** Minutes after waking up for a clock time of the sky, kept inside the waking day: 08:00 for someone
 *  up at 10:00 has already passed (0), 19:00 for someone in bed at 17:00 never comes (the span). */
export const clockAt = (t: Minute, wake: Minute, span: number): number => Math.min(span, Math.max(0, t - wake));

/** The rows as points on the day. A running maximum keeps them in screen order even with an entry
 *  out of time order. */
export function skyPoints(rows: readonly SkyRow[], wake: Minute, span: number): SkyPoint[] {
  let max = 0;
  return rows.map((r) => {
    max = Math.max(max, Math.min(span, sinceWake(r.timeMin, wake)));
    return { y: r.y, at: max };
  });
}

/** Where a moment of the day falls on the screen, between the two rows around it. */
export function yAt(points: readonly SkyPoint[], at: number): number {
  const first = points[0];
  if (!first || at <= first.at) return first?.y ?? 0;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1] as SkyPoint;
    const b = points[i] as SkyPoint;
    if (at <= b.at) return b.at === a.at ? a.y : a.y + ((at - a.at) / (b.at - a.at)) * (b.y - a.y);
  }
  return points.at(-1)?.y ?? 0;
}

/** The moment of the day at a y on the screen: the inverse of yAt. */
export function atY(points: readonly SkyPoint[], y: number): number {
  const first = points[0];
  if (!first || y <= first.y) return first?.at ?? 0;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1] as SkyPoint;
    const b = points[i] as SkyPoint;
    if (y <= b.y) return b.y === a.y ? b.at : a.at + ((y - a.y) / (b.y - a.y)) * (b.at - a.at);
  }
  return points.at(-1)?.at ?? 0;
}

/** How far the sky fades in above waking up and out below going to bed. */
export const SKY_FADE_PX = 44;

/** Two colours closer than this on screen read as a stripe, not as the sky turning. */
export const MIN_STOP_PX = 32;

/** The CSS background: the sky gradient from just above waking up to just below going to bed. Outside
 *  it the screen keeps its own paper; the sun's bloom is its own element (DaySky), so it can breathe.
 *  Hours squeezed into a short stretch (a long gap shown as "10 tiếng") would pile several colours into
 *  a thin band: a colour closer than MIN_STOP_PX to the one kept before it is left out, one at the same
 *  y takes its place, and the last one (night, at going to bed) always stays (2026-10-24: a red sunset
 *  stripe looked out of place). */
export function skyBackground(points: readonly SkyPoint[], wake: Minute, span: number): string {
  const top = points[0]?.y ?? 0;
  const bottom = points.at(-1)?.y ?? 0;
  const placed = SKY_STOPS.map((st) => {
    const at = st.at === 'wake' ? 0 : st.at === 'sleep' ? span : clockAt(st.at, wake, span);
    return { color: st.color, y: Math.round(yAt(points, at)) };
  });
  const kept: { color: string; y: number }[] = [];
  placed.forEach((stop, i) => {
    const before = kept.at(-1);
    if (!before || stop.y - before.y >= MIN_STOP_PX) kept.push(stop);
    // At the very same y the later colour is the one that shows (a clock hour before waking up).
    else if (stop.y === before.y || i === placed.length - 1) kept[kept.length > 1 || stop.y === before.y ? kept.length - 1 : 1] = stop;
  });
  const stops = kept.map((st) => `${st.color} ${st.y}px`);
  const fadeIn = `transparent ${Math.round(top - SKY_FADE_PX)}px`;
  const fadeOut = `transparent ${Math.round(bottom + SKY_FADE_PX)}px`;
  return `linear-gradient(to bottom, ${fadeIn}, ${stops.join(', ')}, ${fadeOut})`;
}

export interface SkyParticle {
  kind: SkyKind;
  /** Percent of the screen's width. */
  x: number;
  y: number;
  /** 0, 1, 2…: picks the particle's own timing, so they do not move in step. */
  n: number;
}

// Fixed spreads rather than random ones: the sky looks the same each time the day is drawn.
const XS = [12, 64, 36, 82, 50, 90, 24, 72, 6, 44, 58, 30];
const DY = [0.1, -0.25, 0.3, -0.1, 0.2, -0.3];

/** The smallest part of the day on screen that still gets something moving in it. */
const MIN_BAND_PX = 24;

/** The moving things in the sky, each in its own part of the day: one per spacing, and at least one
 *  in any part that shows at all, since a day of few rows squeezes hours into a short stretch.
 *  The stars run on a little below going to bed. */
export function skyParticles(points: readonly SkyPoint[], wake: Minute, span: number): SkyParticle[] {
  const out: SkyParticle[] = [];
  for (const band of SKY_BANDS) {
    const from = yAt(points, band.from === 'wake' ? 0 : clockAt(band.from, wake, span));
    const to = band.to === 'sleep' ? yAt(points, span) + SKY_FADE_PX : yAt(points, clockAt(band.to, wake, span));
    const count = to - from < MIN_BAND_PX ? 0 : Math.max(1, Math.min(band.max, Math.floor((to - from) / band.every)));
    const step = (to - from) / Math.max(count, 1);
    for (let i = 0; i < count; i++) {
      out.push({
        kind: band.kind,
        x: XS[(i * 5 + band.kind.length) % XS.length] as number,
        y: Math.round(from + step * (i + 0.5 + (DY[i % DY.length] as number))),
        n: i,
      });
    }
  }
  return out;
}

/** The sun or the moon on the arc for a moment of the day: the sun goes over the arc from waking up to
 *  18:00, then the moon from 18:00 to going to bed. `t` is how far along the arc (0 top, 1 bottom);
 *  `fade` dims the sun over its last quarter hour and brings the moon up over its first. */
export function celestial(at: number, wake: Minute, span: number): { body: 'sun' | 'moon'; t: number; fade: number } {
  const sunset = clockAt(SUNSET_MIN, wake, span);
  const FADE = 15;
  if (at < sunset || sunset >= span) {
    const t = sunset > 0 ? Math.min(1, at / sunset) : 1;
    return { body: 'sun', t, fade: sunset >= span ? 1 : Math.min(1, (sunset - at) / FADE) };
  }
  const t = Math.min(1, (at - sunset) / (span - sunset));
  return { body: 'moon', t, fade: Math.min(1, (at - sunset) / FADE) };
}

/** The sun's colour along its arc: red at dawn, bright at noon, red again at sunset. Mixed from the
 *  --sun-* tokens, so it follows the theme. */
export function sunColor(t: number): string {
  if (t <= 0.5) return `color-mix(in oklab, var(--sun-rise) ${Math.round((1 - t * 2) * 100)}%, var(--sun-noon))`;
  return `color-mix(in oklab, var(--sun-noon) ${Math.round((2 - t * 2) * 100)}%, var(--sun-set))`;
}
