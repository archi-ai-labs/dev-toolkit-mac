// The habit sheet's text links ("Vì sao hỏi điều này?" in Mức, "Vì sao 2 phút?" in the footer) are grid
// items of habit.module.css .section and HabitSheet .footer. A grid item stretches to the whole column,
// which would make each link a full-width 44px tap strip right above the next buttons. jsdom lays
// nothing out, so this reads the rules from the stylesheets (as in today/linePWidth).
import { describe, expect, it } from 'vitest';

// A computed specifier keeps node typings out of the app tsconfig (as in ui/Field.test.tsx).
const fsModule: string = 'node:fs';
const fs = (await import(/* @vite-ignore */ fsModule)) as { readFileSync(path: string, encoding: 'utf8'): string };
const here = (import.meta as ImportMeta & { dirname?: string }).dirname ?? 'src/features/habit';
const strip = (css: string) => css.replace(/\/\*[\s\S]*?\*\//g, '');
const habitCss = strip(fs.readFileSync(`${here}/habit.module.css`, 'utf8'));
const sheetCss = strip(fs.readFileSync(`${here}/HabitSheet.module.css`, 'utf8'));

const rule = (css: string, selector: string) => {
  const match = new RegExp(`(?:^|\\n)${selector.replace(/\./g, '\\.')}\\s*\\{([^}]*)\\}`).exec(css);
  return (match?.[1] ?? '').replace(/\s+/g, ' ');
};

describe('habit sheet links', () => {
  it('sit in grid containers', () => {
    expect(rule(habitCss, '.section')).toContain('display: grid;');
    expect(rule(sheetCss, '.footer')).toContain('display: grid;');
  });

  it('keep their hit area to their text and a 44px height instead of the whole column', () => {
    const link = rule(habitCss, '.link');
    expect(link).toContain('justify-self: start;');
    expect(link).toContain('min-block-size: var(--tap-min);');
    expect(link).toContain('min-inline-size: var(--tap-min);');
  });
});
