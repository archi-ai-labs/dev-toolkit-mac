// The tally strip on a habit row is named for the person it votes for. A habit whose identity is gone
// (a damaged import, say) gets the name without the person, never "phiếu cho người ,".
import { render, screen, within } from '@testing-library/react';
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

describe('the habit row tally strip', () => {
  it('names the person it votes for', () => {
    const row = show(day([identity('i1', { statement: 'đọc sách' })]));
    expect(within(row).getByRole('img', { name: copy.today.tallyLabel(2, 'đọc sách', 2) })).toBeInTheDocument();
  });

  it('without the identity, leaves the person out', () => {
    const row = show(day([]));
    const strip = within(row).getByRole('img', { name: copy.habit.tally.labelNoIdentity(2, 2) });
    expect(strip).toHaveAccessibleName('2 phiếu, 2 phiếu trong 4 tuần gần đây');
  });
});
