import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { applyTheme } from './env';

// index.html declares one theme-color meta per OS scheme, holding that theme's paper colour.
const LIGHT = '#F6F4FA';
const DARK = '#14121D';

function metas() {
  const [light, dark] = [...document.querySelectorAll<HTMLMetaElement>('meta[name="theme-color"]')];
  if (!light || !dark) throw new Error('theme-color metas missing');
  return { light: light.getAttribute('content'), dark: dark.getAttribute('content') };
}

beforeEach(() => {
  document.head.innerHTML = `
    <meta name="theme-color" media="(prefers-color-scheme: light)" content="${LIGHT}" />
    <meta name="theme-color" media="(prefers-color-scheme: dark)" content="${DARK}" />`;
  delete document.documentElement.dataset.theme;
});

afterEach(() => {
  document.head.innerHTML = '';
  delete document.documentElement.dataset.theme;
});

describe('applyTheme', () => {
  it('a chosen theme sets data-theme and paints the browser bar in its paper colour whatever the OS scheme', () => {
    applyTheme('dark');
    expect(document.documentElement.dataset.theme).toBe('dark');
    expect(metas()).toEqual({ light: DARK, dark: DARK });
    applyTheme('light');
    expect(document.documentElement.dataset.theme).toBe('light');
    expect(metas()).toEqual({ light: LIGHT, dark: LIGHT });
  });

  it("'system' removes data-theme and gives each scheme its own colour back", () => {
    applyTheme('dark');
    applyTheme('system');
    expect(document.documentElement.dataset.theme).toBeUndefined();
    expect(metas()).toEqual({ light: LIGHT, dark: DARK });
  });

  it("Dev Buddy's theme wins over the page's own setting", () => {
    document.documentElement.dataset.hostTheme = 'dark';
    applyTheme('light');
    expect(document.documentElement.dataset.theme).toBe('dark');
    delete document.documentElement.dataset.hostTheme;
  });

  it('is harmless without theme-color metas', () => {
    document.head.innerHTML = '';
    expect(() => applyTheme('dark')).not.toThrow();
    expect(document.documentElement.dataset.theme).toBe('dark');
  });
});
