import { describe, expect, it } from 'vitest';
import { vi } from '../copy/vi';
import { ACTIVITY_ICONS } from '../domain/activityIcon';
import { ICON_SECTIONS } from './iconSections';

describe('icon picker groups', () => {
  it('offer every icon exactly once', () => {
    const listed = ICON_SECTIONS.flatMap((s) => s.icons);
    expect([...listed].sort()).toEqual([...ACTIVITY_ICONS].sort());
  });

  it('say beside a sheet’s title what the row shows and why', () => {
    expect(vi.icons.line(undefined, 'coffee', 'dot')).toBe('Tự chọn: Cà phê');
    expect(vi.icons.line(undefined, undefined, 'dot')).toBe('Tự chọn: chấm tròn');
    expect(vi.icons.line('tea', 'coffee', 'dot')).toBe('Trà');
    expect(vi.icons.line('dot', 'coffee', 'dot')).toBe('Chỉ chấm tròn');
    // A habit's plain mark is its small square.
    expect(vi.icons.line(undefined, undefined, 'square')).toBe('Tự chọn: ô vuông');
    expect(vi.icons.line('dot', 'book', 'square')).toBe('Chỉ ô vuông');
  });

  it('each have a title, and every icon a distinct name that is not a group title', () => {
    const titles = ICON_SECTIONS.map((s) => vi.icons.sections[s.id]);
    for (const title of titles) expect(title).toBeTruthy();
    const names = ACTIVITY_ICONS.map((i) => vi.icons.names[i]);
    expect(new Set(names).size).toBe(names.length);
    expect(names.filter((n) => (titles as string[]).includes(n))).toEqual([]);
  });
});
