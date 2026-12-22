import type { Minute } from '../../domain/types';

// The day drawn as one arc (SkyCard): waking up at its left end, going to bed at its right, the sun or the
// moon where the clock is, a dot for each habit at its hour. Pure, so the placing is testable.

/** The clock time the sun sets and the moon takes over. */
export const SUNSET_MIN: Minute = 18 * 60;

/** The sky's colours by the clock. */
const SKY_STOPS: readonly { at: Minute; color: string }[] = [
  { at: 4 * 60, color: 'var(--sky-night)' },
  { at: 6 * 60, color: 'var(--sky-dawn)' },
  { at: 8 * 60, color: 'var(--sky-morning)' },
  { at: 11 * 60, color: 'var(--sky-day)' },
  { at: 15 * 60, color: 'var(--sky-afternoon)' },
  { at: 17 * 60 + 30, color: 'var(--sky-sunset)' },
  { at: 18 * 60 + 30, color: 'var(--sky-dusk)' },
  { at: 20 * 60, color: 'var(--sky-night)' },
];

/** The waking day: minutes from waking up to going to bed (a bedtime after midnight is the same night). */
export function daySpan(wake: Minute, sleep: Minute): number {
  const span = (((sleep - wake) % 1440) + 1440) % 1440;
  return span === 0 ? 1440 : span;
}

/** How far along the waking day a clock time is, 0 at waking up and 1 at going to bed. A time in the night
 *  sits at the end it is nearer to. */
export function dayShare(t: Minute, wake: Minute, sleep: Minute): number {
  const span = daySpan(wake, sleep);
  const at = (((t - wake) % 1440) + 1440) % 1440;
  if (at <= span) return at / span;
  return at - span < 1440 - at ? 1 : 0;
}

/** The sky's colour at a clock time: a mix of the two colours around it, so it turns through the day. */
export function skyColor(t: Minute): string {
  const i = SKY_STOPS.findLastIndex((s) => s.at <= t);
  const a = SKY_STOPS[i];
  const b = SKY_STOPS[i + 1];
  if (!a || !b) return 'var(--sky-night)';
  return `color-mix(in oklab, ${b.color} ${Math.round(((t - a.at) / (b.at - a.at)) * 100)}%, ${a.color})`;
}

export type SkyBody = 'sun' | 'moon';
/** What is up: the sun from 05:00 to sunset, else the moon. */
export const skyBody = (t: Minute): SkyBody => (t >= 5 * 60 && t < SUNSET_MIN ? 'sun' : 'moon');

/** The point `share` of the way along an arc from (x0, y0) over a top `rise` higher to (x1, y0). */
export function onArc(share: number, arc: { x0: number; x1: number; y0: number; rise: number }): { x: number; y: number } {
  const a = Math.PI * (1 - Math.min(1, Math.max(0, share)));
  const mid = (arc.x0 + arc.x1) / 2;
  return { x: mid + Math.cos(a) * ((arc.x1 - arc.x0) / 2), y: arc.y0 - Math.sin(a) * arc.rise };
}
