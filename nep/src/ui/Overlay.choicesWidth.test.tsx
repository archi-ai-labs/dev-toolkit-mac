// The toast's feel choices at 400px, half of Dev Buddy's page (SPEC §14.4 T1 Style), worked out from the CSS: jsdom lays nothing
// out, so the widths come from the stylesheets and the font's advance widths (as in today/linePWidth).
import { describe, expect, it } from 'vitest';
import { vi } from '../copy/vi';
import { FEELS } from '../domain/feel';
import type { Feel } from '../domain/types';

// A computed specifier keeps node typings out of the app tsconfig (as in ui/Field.test.tsx).
const fsModule: string = 'node:fs';
const fs = (await import(/* @vite-ignore */ fsModule)) as { readFileSync(path: string, encoding: 'utf8'): string };
const here = (import.meta as ImportMeta & { dirname?: string }).dirname ?? 'src/ui';
const css = fs.readFileSync(`${here}/Overlay.module.css`, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '');
const tsx = fs.readFileSync(`${here}/Overlay.tsx`, 'utf8');
const tokens = fs.readFileSync(`${here}/../styles/tokens.css`, 'utf8');

const rule = (selector: string) => {
  const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const match = new RegExp(`(?:^|\\n)${escaped}\\s*\\{([^}]*)\\}`).exec(css);
  return (match?.[1] ?? '').replace(/\s+/g, ' ');
};
const prop = (selector: string, name: string) => new RegExp(`(?:^|;)\\s*${name}:\\s*([^;]+);`).exec(rule(selector))?.[1] ?? '';
/** A length in px: `12px`, or a `var(--token)` defined in px in tokens.css. */
const px = (value: string): number => {
  const v = value.trim();
  const token = /^var\((--[\w-]+)\)$/.exec(v)?.[1];
  const raw = token ? new RegExp(`${token}:\\s*([^;]+);`).exec(tokens)?.[1] : v;
  return Number(/^(-?[\d.]+)px$/.exec(raw?.trim() ?? '')?.[1] ?? Number.NaN);
};

/** Be Vietnam Pro 600 advance widths (per 1000 em) for the characters of the three choices, from the
 *  hmtx table of node_modules/@fontsource/be-vietnam-pro/files/*-600-normal.woff. */
const ADVANCE: Record<string, number> = {
  ' ': 230, N: 743, V: 732, a: 652, c: 624, g: 654, h: 600, n: 590, q: 662, s: 527, u: 581,
  á: 660, ặ: 660, ẹ: 615, ứ: 598, ừ: 598,
};
const META_PX = 16 * Number(/--text-meta:\s*\d+\s+([\d.]+)rem/.exec(tokens)?.[1] ?? Number.NaN);
const textWidth = (s: string) => ([...s].reduce((w, c) => w + (ADVANCE[c] ?? Number.NaN), 0) * META_PX) / 1000;

const gutter = px('var(--gutter)');
const [, padRight = '', , padLeft = ''] = prop('.toast', 'padding').split(' ');
const rowGap = px(prop('.toastChoices', 'gap'));
const pad = px(prop('.toastChoice', 'padding-inline'));
const border = px(prop('.toastChoice', 'border').split(' ')[0] ?? '');
const iconGap = px(prop('.toastChoice', 'gap'));
const pressedPad = px(prop(".toastChoice[aria-pressed='true']", 'padding-inline'));
const ICON = Number(/name="check" size=\{(\d+)\}/.exec(tsx)?.[1] ?? Number.NaN);

/** The toast's content box on a phone `viewport` px wide. */
const contentBox = (viewport: number) => viewport - 2 * gutter - px(padLeft) - px(padRight);

/** The one-line row of the three choices, with `pressed` showing its check. */
function rowWidth(pressed: Feel | undefined): number {
  const choices = FEELS.map((f) => {
    const label = textWidth(vi.habit.feel.options[f]);
    return f === pressed ? label + ICON + iconGap + 2 * pressedPad + 2 * border : label + 2 * pad + 2 * border;
  });
  return choices.reduce((a, b) => a + b, 0) + (FEELS.length - 1) * rowGap;
}

describe('toast choices at 400px', () => {
  it('reads its geometry from the stylesheets', () => {
    expect({ gutter, padLeft: px(padLeft), padRight: px(padRight), rowGap, pad, border, ICON, META_PX }).toEqual({
      gutter: 20,
      // 12 since the tone icon leads the toast (2026-10-24); the choices row takes the full width.
      padLeft: 12,
      padRight: 8,
      rowGap: 8,
      pad: 8,
      border: 1,
      ICON: 16,
      META_PX: 12.5,
    });
    expect(iconGap).toBeGreaterThan(0);
    expect(pressedPad).toBeGreaterThan(0);
    for (const f of FEELS) expect(textWidth(vi.habit.feel.options[f]), f).toBeGreaterThan(0);
  });

  it('fit on one line, with or without a pressed choice (SPEC §14.4: one line)', () => {
    expect(contentBox(400)).toBe(340);
    for (const pressed of [undefined, ...FEELS]) {
      expect(rowWidth(pressed), `pressed: ${pressed ?? 'none'}`).toBeLessThanOrEqual(contentBox(400));
    }
  });

  it('a press moves the choices after it by at most 10px', () => {
    for (const f of FEELS) expect(rowWidth(f) - rowWidth(undefined)).toBeLessThanOrEqual(10);
  });

  it('wrap instead of running past the toast on a narrower screen or under page zoom', () => {
    expect(rule('.toastChoices')).toContain('flex-wrap: wrap;');
    // Safari page zoom 125% on a 375pt phone: 300 CSS px, where one line no longer fits.
    expect(rowWidth('heavy')).toBeGreaterThan(contentBox(300));
  });
});
