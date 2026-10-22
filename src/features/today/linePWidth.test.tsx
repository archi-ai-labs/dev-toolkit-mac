// Line P's room for strokes (SPEC §13.5), worked out from the CSS: jsdom lays nothing out, so the
// widths come from the stylesheets and the font's advance widths, the way Tally measures them.
import { describe, expect, it } from 'vitest';
import { vi } from '../../copy/vi';
import { tallyLayout } from '../../domain/votes';

// A computed specifier keeps node typings out of the app tsconfig (as in ui/Field.test.tsx).
const fsModule: string = 'node:fs';
const fs = (await import(/* @vite-ignore */ fsModule)) as { readFileSync(path: string, encoding: 'utf8'): string };
const here = (import.meta as ImportMeta & { dirname?: string }).dirname ?? 'src/features/today';
const rowCss = fs.readFileSync(`${here}/EntryRow.module.css`, 'utf8');
const timelineCss = fs.readFileSync(`${here}/Timeline.module.css`, 'utf8');

const rule = (css: string, selector: string) => {
  const match = new RegExp(`(?:^|\\n)${selector.replace(/\./g, '\\.')}\\s*\\{([^}]*)\\}`).exec(css);
  return (match?.[1] ?? '').replace(/\s+/g, ' ');
};
const px = (text: string, re: RegExp) => Number(re.exec(text)?.[1] ?? 0);

/** Be Vietnam Pro 500 advance widths (per 1000 em) for the characters of "Đã tránh {n} lần", from the
 *  hmtx table of node_modules/@fontsource/be-vietnam-pro/files/*-500-normal.woff. */
const ADVANCE: Record<string, number> = {
  ' ': 230, '0': 684, '1': 400, '2': 655, '3': 667, '4': 713, '5': 667, '6': 687, '7': 595, '8': 645, '9': 687,
  h: 591, l: 266, n: 581, r: 404, t: 431, á: 656, ã: 656, Đ: 787, ầ: 656,
};
const SMALL_PX = 13; // --text-small, the count's font
const textWidth = (s: string) => ([...s].reduce((w, c) => w + (ADVANCE[c] ?? Number.NaN), 0) * SMALL_PX) / 1000;
const CH = ((ADVANCE['0'] ?? Number.NaN) * SMALL_PX) / 1000;

const GUTTER = 16; // AppShell
const COUNT_GAP = 8; // Tally: the gap before the count (.count margin-inline-start)
const labelX = px(timelineCss, /--tl-label-x:\s*(\d+)px/);
const reserve = px(rule(rowCss, '.planLines'), /max-width:\s*calc\(100% - var\(--tl-label-x\) - (\d+)px\)/);
const pileEnd = px(rule(rowCss, '.pile'), /margin-inline-end:\s*(-?\d+)px/);
const boxCh = px(rule(rowCss, '.pileCount'), /min-inline-size:\s*([\d.]+)ch/);

/** Whole stroke groups Line P shows on a phone `viewport` px wide, with `total` in the count. */
function groups(viewport: number, total: number): number {
  const content = viewport - 2 * GUTTER;
  const pile = content - labelX - reserve - pileEnd;
  const box = Math.max(boxCh * CH, textWidth(vi.breakPlan.row.count(total)));
  // Tally reads clientWidth and offsetWidth, which are whole pixels.
  return tallyLayout(1, Math.floor(pile) - Math.round(box) - COUNT_GAP, 'strip').groupsPerRow;
}

/** A habit row's strip holds 4 weeks at one stroke a day. */
const HABIT_STRIP_GROUPS = Math.ceil(28 / 5);

describe('Line P', () => {
  it('reads its geometry from the stylesheets', () => {
    expect({ labelX, reserve, boxCh }).toEqual({ labelX: 72, reserve: 54, boxCh: expect.any(Number) });
    expect(boxCh).toBeGreaterThan(0);
  });

  it('holds every count up to 999 in its fixed box, so a tap never takes room from the strokes', () => {
    for (let n = 1; n <= 999; n++) expect(textWidth(vi.breakPlan.row.count(n)), `count ${n}`).toBeLessThanOrEqual(boxCh * CH);
  });

  it('fits at least 3 groups at 320px and a habit row’s 6 at 375px and 390px', () => {
    expect(groups(320, 12)).toBeGreaterThanOrEqual(3);
    expect(groups(375, 12)).toBeGreaterThanOrEqual(HABIT_STRIP_GROUPS);
    expect(groups(390, 12)).toBeGreaterThanOrEqual(HABIT_STRIP_GROUPS);
  });

  it('keeps the same room from the first avoidance to the 999th', () => {
    for (const viewport of [320, 360, 375, 390]) {
      const room = new Set([1, 9, 10, 99, 100, 444, 999].map((n) => groups(viewport, n)));
      expect(room.size, `${viewport}px`).toBe(1);
    }
  });

  it('runs under the AvoidControl column, so the control is stacked above it', () => {
    expect(pileEnd).toBeLessThan(0);
    expect(rule(rowCss, '.avoid')).toContain('z-index: 1;');
  });
});
