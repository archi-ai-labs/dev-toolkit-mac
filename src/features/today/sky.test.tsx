import { describe, expect, it } from 'vitest';
import {
  atY,
  celestial,
  clockAt,
  daySpan,
  MIN_STOP_PX,
  SKY_FADE_PX,
  skyBackground,
  skyParticles,
  skyPoints,
  sinceWake,
  sunColor,
  yAt,
} from './sky';

const h = (hours: number) => Math.round(hours * 60);

/** A 06:00–22:00 day: 06:00 at y100, 12:00 at y300, 18:00 at y500, 22:00 at y900. */
const WAKE = h(6);
const SPAN = daySpan(h(6), h(22));
const POINTS = skyPoints(
  [
    { y: 100, timeMin: h(6) },
    { y: 300, timeMin: h(12) },
    { y: 500, timeMin: h(18) },
    { y: 900, timeMin: h(22) },
  ],
  WAKE,
  SPAN,
);

/** The y of each sky colour in the gradient, in order: dawn … night. */
function stopYs(bg: string): number[] {
  return [...bg.matchAll(/var\(--sky-[a-z]+\) (-?\d+)px/g)].map((m) => Number(m[1]));
}

describe('the waking day', () => {
  it('runs from waking up to going to bed, a bedtime after midnight being the same night', () => {
    expect(daySpan(h(6.5), h(23))).toBe(h(16.5));
    expect(daySpan(h(7), h(1))).toBe(h(18));
    expect(sinceWake(h(0.5), h(7))).toBe(h(17.5));
  });

  it('keeps the clock hours of the sky inside it', () => {
    expect(clockAt(h(8), h(10), h(14))).toBe(0);
    expect(clockAt(h(19), h(6), h(11))).toBe(h(11));
    expect(clockAt(h(18), h(6), SPAN)).toBe(h(12));
  });

  it('keeps the rows in screen order when one is out of time order', () => {
    const points = skyPoints(
      [
        { y: 0, timeMin: h(6) },
        { y: 100, timeMin: h(18) },
        { y: 200, timeMin: h(9) },
      ],
      WAKE,
      SPAN,
    );
    expect(points.map((p) => p.at)).toEqual([0, h(12), h(12)]);
  });

  it('turns a moment into a y and back', () => {
    // Moments count from waking up: 3 hours in is 09:00.
    expect(yAt(POINTS, h(3))).toBe(200);
    expect(atY(POINTS, 200)).toBe(h(3));
    expect(atY(POINTS, 700)).toBe(h(14));
  });
});

describe('skyBackground', () => {
  it('puts dawn on waking up, sunset by the clock, night on going to bed', () => {
    const ys = stopYs(skyBackground(POINTS, WAKE, SPAN));
    // dawn, 08:00, 11:00, 15:00, 17:30, 18:15, 19:00, bed
    expect(ys[0]).toBe(100);
    expect(ys[4]).toBe(Math.round(300 + (5.5 / 6) * 200));
    expect(ys[6]).toBe(600);
    expect(ys.at(-1)).toBe(900);
  });

  it('fades in just above waking up and out just below going to bed', () => {
    const bg = skyBackground(POINTS, WAKE, SPAN);
    expect(bg).toContain(`transparent ${100 - SKY_FADE_PX}px`);
    expect(bg).toContain(`transparent ${900 + SKY_FADE_PX}px`);
  });

  it('leaves out colours squeezed together, so no thin stripe of sunset shows', () => {
    // 08:30 to 18:30 in 40px, as a "10 tiếng" gap shows it.
    const squeezed = skyPoints(
      [
        { y: 0, timeMin: h(6.5) },
        { y: 200, timeMin: h(8.5) },
        { y: 240, timeMin: h(18.5) },
        { y: 500, timeMin: h(23) },
      ],
      h(6.5),
      daySpan(h(6.5), h(23)),
    );
    const bg = skyBackground(squeezed, h(6.5), daySpan(h(6.5), h(23)));
    expect(bg).not.toContain('--sky-sunset');
    expect(bg).toContain('var(--sky-night) 500px');
    const ys = stopYs(bg);
    expect(ys.every((y, i) => i === 0 || y - (ys[i - 1] as number) >= MIN_STOP_PX || i === ys.length - 1)).toBe(true);
  });

  it('starts at morning for someone up after 08:00', () => {
    const late = skyPoints(
      [
        { y: 0, timeMin: h(10) },
        { y: 600, timeMin: h(22) },
      ],
      h(10),
      daySpan(h(10), h(22)),
    );
    const bg = skyBackground(late, h(10), daySpan(h(10), h(22)));
    expect(bg).toContain('var(--sky-morning) 0px');
    expect(bg).not.toContain('--sky-dawn');
  });
});

describe('celestial', () => {
  it('has the sun over the arc until 18:00, then the moon until bed', () => {
    expect(celestial(h(6), WAKE, SPAN)).toEqual({ body: 'sun', t: 0.5, fade: 1 });
    expect(celestial(h(14), WAKE, SPAN)).toMatchObject({ body: 'moon', t: 0.5 });
    expect(celestial(SPAN, WAKE, SPAN)).toMatchObject({ body: 'moon', t: 1, fade: 1 });
  });

  it('sets the sun over its last quarter hour and brings the moon up over its first', () => {
    expect(celestial(h(12) - 5, WAKE, SPAN).fade).toBeCloseTo(1 / 3);
    expect(celestial(h(12) + 5, WAKE, SPAN).fade).toBeCloseTo(1 / 3);
  });

  it('keeps the sun all day for someone in bed before 18:00', () => {
    const span = daySpan(h(5), h(17));
    expect(celestial(span, h(5), span)).toEqual({ body: 'sun', t: 1, fade: 1 });
  });
});

describe('skyParticles', () => {
  it('puts each kind in its own part of the day', () => {
    const things = skyParticles(POINTS, WAKE, SPAN);
    const ys = (kind: string) => things.filter((p) => p.kind === kind).map((p) => p.y);
    expect(Math.max(...ys('mist'))).toBeLessThanOrEqual(yAt(POINTS, h(2)));
    expect(ys('flock')).toHaveLength(1);
    expect(ys('shooting')).toHaveLength(1);
    expect(Math.min(...ys('star'))).toBeGreaterThanOrEqual(yAt(POINTS, h(13)) - 30);
    expect(Math.max(...ys('star'))).toBeLessThanOrEqual(900 + SKY_FADE_PX);
  });

  it('keeps one in a squeezed part of the day, none in one too short to see', () => {
    const squeezed = (px: number) =>
      skyPoints(
        [
          { y: 0, timeMin: h(6) },
          { y: 100, timeMin: h(8.5) },
          { y: 100 + px, timeMin: h(16) },
          { y: 600, timeMin: h(22) },
        ],
        WAKE,
        SPAN,
      );
    const clouds = (px: number) => skyParticles(squeezed(px), WAKE, SPAN).filter((p) => p.kind === 'cloud').length;
    // 08:30–16:00 in 40px: one cloud; in 20px: none.
    expect(clouds(40)).toBe(1);
    expect(clouds(20)).toBe(0);
  });
});

describe('sunColor', () => {
  it('is the rising colour at dawn, noon at the top, the setting colour at the end', () => {
    expect(sunColor(0)).toBe('color-mix(in oklab, var(--sun-rise) 100%, var(--sun-noon))');
    expect(sunColor(0.5)).toBe('color-mix(in oklab, var(--sun-rise) 0%, var(--sun-noon))');
    expect(sunColor(1)).toBe('color-mix(in oklab, var(--sun-noon) 0%, var(--sun-set))');
  });
});
