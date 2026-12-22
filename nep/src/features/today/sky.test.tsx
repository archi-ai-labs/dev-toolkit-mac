import { describe, expect, it } from 'vitest';
import { dayShare, daySpan, onArc, skyBody, skyColor } from './sky';

const h = (hours: number) => Math.round(hours * 60);

describe('the waking day', () => {
  it('runs from waking up to going to bed, a bedtime after midnight being the same night', () => {
    expect(daySpan(h(6.5), h(23))).toBe(h(16.5));
    expect(daySpan(h(7), h(1))).toBe(h(18));
  });

  it('places a clock time along it', () => {
    expect(dayShare(h(6), h(6), h(22))).toBe(0);
    expect(dayShare(h(14), h(6), h(22))).toBe(0.5);
    expect(dayShare(h(0.5), h(7), h(1))).toBeCloseTo(17.5 / 18);
  });

  it('keeps a time in the night at the nearer end', () => {
    expect(dayShare(h(23), h(6), h(22))).toBe(1);
    expect(dayShare(h(5), h(6), h(22))).toBe(0);
  });
});

describe('the sky', () => {
  it('turns from one colour to the next by the clock', () => {
    expect(skyColor(h(8))).toBe('color-mix(in oklab, var(--sky-day) 0%, var(--sky-morning))');
    expect(skyColor(h(9.5))).toBe('color-mix(in oklab, var(--sky-day) 50%, var(--sky-morning))');
    expect(skyColor(h(22))).toBe('var(--sky-night)');
    expect(skyColor(h(2))).toBe('var(--sky-night)');
  });

  it('has the sun until 18:00, then the moon', () => {
    expect(skyBody(h(6))).toBe('sun');
    expect(skyBody(h(18) - 1)).toBe('sun');
    expect(skyBody(h(18))).toBe('moon');
    expect(skyBody(h(3))).toBe('moon');
  });

  it('puts the ends and the top of the arc where they are', () => {
    const arc = { x0: 20, x1: 220, y0: 100, rise: 60 };
    expect(onArc(0, arc).x).toBeCloseTo(20);
    expect(onArc(0, arc).y).toBeCloseTo(100);
    expect(onArc(0.5, arc)).toEqual({ x: 120, y: 40 });
    expect(onArc(1, arc).x).toBeCloseTo(220);
  });
});
