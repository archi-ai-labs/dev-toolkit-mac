import { describe, expect, it } from 'vitest';

// Domain code is pure: no clock, no randomness, no browser globals, nothing imported from outside
// src/domain. BUILD.md "Rules" and SPEC §8. This reads every non-test source file in src/domain.

interface Fs {
  readdirSync(path: URL): string[];
  readFileSync(path: URL, encoding: 'utf8'): string;
}
// A computed specifier keeps node typings out of the app tsconfig (its `types` has no "node").
const fsModule: string = 'node:fs';
const fs = (await import(/* @vite-ignore */ fsModule)) as Fs;

const dir = new URL('./', import.meta.url);
const sources = fs
  .readdirSync(dir)
  .filter((f) => f.endsWith('.ts') && !f.endsWith('.test.ts') && !f.endsWith('.d.ts'))
  .sort()
  .map((name) => ({ name, code: stripComments(fs.readFileSync(new URL(name, dir), 'utf8')) }));

/** Prose in comments may say "document." or "window."; only code counts. */
function stripComments(src: string): string {
  return src.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/(^|[^:\\'"`])\/\/.*$/gm, '$1');
}

const BANNED: [string, RegExp][] = [
  ['Date.now(', /\bDate\.now\s*\(/],
  ['argless new Date()', /\bnew\s+Date\s*\(\s*\)/],
  ['Math.random(', /\bMath\.random\s*\(/],
  ['localStorage', /\blocalStorage\b/],
  ['window.', /\bwindow\s*\.\s*[A-Za-z_$]/],
  ['document.', /\bdocument\s*\.\s*[A-Za-z_$]/],
];

describe('domain purity', () => {
  it('finds the domain sources', () => {
    expect(sources.map((s) => s.name)).toEqual(
      expect.arrayContaining([
        'time.ts',
        'text.ts',
        'seed.ts',
        'types.ts',
        'breakPlan.ts',
        'breakDraft.ts',
        'breakCommands.ts',
        'feel.ts',
        'review.ts',
        'scorecardRuns.ts',
        'reflectCommands.ts',
      ]),
    );
  });

  it.each(BANNED)('no domain source uses %s', (_label, re) => {
    expect(sources.filter((s) => re.test(s.code)).map((s) => s.name)).toEqual([]);
  });

  it('imports only from inside src/domain', () => {
    const outside = sources.flatMap((s) =>
      [...s.code.matchAll(/\b(?:from|import)\s*\(?\s*['"]([^'"]+)['"]/g)]
        .map((m) => m[1] ?? '')
        .filter((spec) => !spec.startsWith('./'))
        .map((spec) => `${s.name}: ${spec}`),
    );
    expect(outside).toEqual([]);
  });

  it('catches the patterns it bans', () => {
    const probe = stripComments(
      ['// window.x is fine in a comment', 'const t = Date.now();', 'const d = new Date( );', 'document.title'].join('\n'),
    );
    expect(BANNED.filter(([, re]) => re.test(probe)).map(([label]) => label)).toEqual([
      'Date.now(',
      'argless new Date()',
      'document.',
    ]);
  });
});
