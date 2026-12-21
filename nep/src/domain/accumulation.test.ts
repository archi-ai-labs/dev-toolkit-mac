import { describe, expect, it } from 'vitest';
import { formatCompound } from '../copy/format';
import { compound } from './accumulation';

// The "cham" About card only: a static illustration, never applied to user data.
describe('compound', () => {
  it('1% better every day for a year is about 37.78 times', () => {
    expect(Math.abs(compound(0.01, 365) - 37.78)).toBeLessThanOrEqual(0.01);
  });

  it('1% worse every day for a year leaves about 0.0255', () => {
    expect(compound(-0.01, 365)).toBeCloseTo(0.0255, 4);
  });

  it('is 1 with no days or no change', () => {
    expect(compound(0.01, 0)).toBe(1);
    expect(compound(0, 365)).toBe(1);
  });
});

describe('formatCompound', () => {
  it('gives "37,8" and "0,03" for the card', () => {
    expect(formatCompound(compound(0.01, 365))).toBe('37,8');
    expect(formatCompound(compound(-0.01, 365))).toBe('0,03');
  });
});
