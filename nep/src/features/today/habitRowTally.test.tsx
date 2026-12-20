// This week's seven dots on a habit row, and the count after them. A habit whose identity is gone (a
// damaged import, say) reads the same: the dots never name the person.
import { cleanup, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed } from '../../domain/__fixtures__/builders';
import type { AppData, Identity } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { TodayScreen } from './TodayScreen';

vi.mock('../wizard/start', () => ({
  useStartHabit: () => vi.fn(),
  useStartReanchor: () => vi.fn(),
  useResumeDraft: () => vi.fn(),
}));

const NOW = new Date(2026, 9, 22, 7, 40); // Thursday 22/10

function day(identities: Identity[]): AppData {
  const base = appData();
  return appData({
    identities: byId(...identities),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=', location: 'bàn ăn' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(habit('h1', { startDate: '2026-10-15' })),
    checkIns: keyed(done('h1', '2026-10-20'), done('h1', '2026-10-21')),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

function show(data: AppData) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  render(
    <Router hook={memoryLocation({ path: '/' }).hook}>
      <TodayScreen />
    </Router>,
  );
  return screen.getByRole('button', { name: 'Đã làm: Mở sách, đọc 1 trang' }).closest('li') as HTMLElement;
}

beforeEach(() => {
  setFixedNow(NOW);
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
});
afterEach(() => setFixedNow(null));

describe('the habit row week dots', () => {
  it('read as the days done this week and the total, with "{n} lần" after them', () => {
    const row = show(day([identity('i1', { statement: 'đọc sách' })]));
    const week = within(row).getByRole('img', { name: copy.today.weekLabel(2, 2) });
    expect(week).toHaveAccessibleName('Tuần này đã làm 2 ngày, tổng cộng 2 lần');
    // Monday first: Tuesday and Wednesday are done, Thursday is today.
    expect(Array.from(week.children).map((d) => d.className.includes('done'))).toEqual([false, true, true, false, false, false, false]);
    expect(week.children[3]?.className).toMatch(/today/);
    expect(within(row).getByText('2 lần')).toBeInTheDocument();
  });

  it('never say "phiếu", with or without the identity', () => {
    expect(show(day([identity('i1', { statement: 'đọc sách' })])).textContent).not.toMatch(/phiếu/);
    cleanup();
    const row = show(day([]));
    expect(row.textContent).not.toMatch(/phiếu/);
    expect(within(row).getByRole('img', { name: copy.today.weekLabel(2, 2) })).toBeInTheDocument();
  });
});
