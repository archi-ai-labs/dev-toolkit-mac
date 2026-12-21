import { describe, expect, it } from 'vitest';
import { REVIEW_TEXT_MAX, reviewNote } from './review';
import { clampText, MAX_TEXT, storedText } from './textLimit';

function rng(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
}

// Single units and pairs, including lone surrogates that random joins may pair up, a combining mark and
// the spaces trim() removes, so cuts land on every kind of boundary.
const PIECES = ['a', 'Z', 'é', 'Đ', 'ọ', '́', ' ', '\n', ' ', '😀', '👍🏽', '\ud83d', '\ude00', '.', '\t'];

function randomText(r: () => number, n: number): string {
  let s = '';
  for (let i = 0; i < n; i++) s += PIECES[Math.floor(r() * PIECES.length)] ?? '';
  return s;
}

const hasLoneSurrogate = (s: string) => /[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/.test(s);

// ---------- the cut the commands and imports now share, against the one reviewNote has always used ----------

/** The code-point cut reviewNote makes, kept as the reference clampText must match. */
const refClamp = (s: string, max: number) => Array.from(s).slice(0, max).join('');
/** commands.optionalText and breakCommands.optText before the cap: trimmed text. */
const oldStored = (s: string) => s.trim();

describe('clampText', () => {
  it('cuts the same as Array.from(s).slice(0, max) on random text with pairs and lone surrogates', () => {
    for (let seed = 1; seed <= 400; seed++) {
      const r = rng(seed);
      const s = randomText(r, Math.floor(r() * 60));
      for (const max of [0, 1, Math.floor(r() * 40), s.length, s.length + 1]) {
        expect(clampText(s, max), `seed ${seed} max ${max}`).toBe(refClamp(s, max));
      }
    }
  });

  it('returns the string itself when it fits, and never splits a pair at MAX_TEXT', () => {
    const emoji = '😀'.repeat(MAX_TEXT);
    expect(emoji).toHaveLength(2 * MAX_TEXT);
    expect(clampText(emoji)).toBe(emoji);
    const over = `a${emoji}`;
    const cut = clampText(over);
    expect(cut).toBe(`a${'😀'.repeat(MAX_TEXT - 1)}`);
    expect(Array.from(cut)).toHaveLength(MAX_TEXT);
    expect(hasLoneSurrogate(cut)).toBe(false);
    expect(clampText('x'.repeat(MAX_TEXT + 1))).toBe('x'.repeat(MAX_TEXT));
  });

  it('reads only MAX_TEXT code points of a 50-million-character string', () => {
    const huge = `${'😀'.repeat(10)}${'x'.repeat(50_000_000)}`;
    huge.codePointAt(0); // flatten the rope outside the timing
    const started = performance.now();
    const cut = clampText(huge);
    const elapsed = performance.now() - started;
    expect(cut).toBe(`${'😀'.repeat(10)}${'x'.repeat(MAX_TEXT - 10)}`);
    expect(elapsed).toBeLessThan(100);
  });
});

describe('storedText', () => {
  it('stores what the commands stored before wherever the trimmed text fits MAX_TEXT', () => {
    for (let seed = 1; seed <= 400; seed++) {
      const r = rng(seed);
      const s = randomText(r, Math.floor(r() * 80));
      expect(storedText(s), `seed ${seed}`).toBe(oldStored(s));
    }
  });

  it("cuts a longer text the way reviewNote cuts a note: trimmed, cut by code points, trimmed at the cut", () => {
    // reviewNote is the same algorithm at REVIEW_TEXT_MAX; at MAX_TEXT, compared through refClamp.
    for (let seed = 1; seed <= 200; seed++) {
      const r = rng(seed);
      const s = `${randomText(r, 3)}${randomText(r, REVIEW_TEXT_MAX + Math.floor(r() * 40))}`;
      expect(clampText(s.trim(), REVIEW_TEXT_MAX).trimEnd() || undefined, `seed ${seed}`).toBe(reviewNote(s));
      const long = `${randomText(r, 4)}${'ọ'.repeat(MAX_TEXT - 3)}${randomText(r, 10)}`;
      expect(storedText(long), `seed ${seed}`).toBe(refClamp(long.trim(), MAX_TEXT).trimEnd());
    }
    expect(storedText(`  ${'x'.repeat(MAX_TEXT - 1)} yz  `)).toBe('x'.repeat(MAX_TEXT - 1));
  });
});
