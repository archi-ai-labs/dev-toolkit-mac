import { act, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { useUIStore } from '../../store/uiStore';
import { TodayScreen } from './TodayScreen';

vi.mock('../wizard/start', () => ({
  useStartHabit: () => vi.fn(),
  useStartReanchor: () => vi.fn(),
  useResumeDraft: () => vi.fn(),
}));

const t = copy.today;
const TODAY = '2026-10-22';
const NOW = new Date(2026, 9, 22, 7, 40);
const back = (n: number) => addDays(TODAY, -n);

/** One habit, done every day until `silent` days ago. */
function day(silent: number): AppData {
  const base = appData();
  const checkIns = [];
  for (let n = silent + 1; n <= 20; n++) checkIns.push(done('h1', back(n)));
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: back(30) })),
    checkIns: keyed(...checkIns),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

function setup(data: AppData) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  const location = memoryLocation({ path: '/', record: true });
  return render(
    <Router hook={location.hook}>
      <TodayScreen />
    </Router>,
  );
}

const store = () => useAppStore.getState().data;

beforeEach(() => {
  setFixedNow(NOW);
  useDraftStore.setState({ draft: null, stash: null });
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
});
afterEach(() => {
  vi.unstubAllGlobals();
  setFixedNow(null);
});

describe('T1 away card', () => {
  it('takes the place of the per-day card after three silent days, and not before', () => {
    const { unmount } = setup(day(2));
    expect(screen.queryByText(t.awayTitle(2))).not.toBeInTheDocument();
    expect(screen.getByText(t.backfillYesterdayShort)).toBeInTheDocument();
    unmount();
    setup(day(9));
    expect(screen.getByText(t.awayTitle(9))).toBeInTheDocument();
    expect(screen.getByText(t.awayRange('13/10', '21/10'))).toBeInTheDocument();
    expect(screen.queryByText(t.backfillYesterdayShort)).not.toBeInTheDocument();
  });

  it('pauses the whole stretch in one tap, says so with Hoàn tác, and Hoàn tác brings the card back', async () => {
    const user = userEvent.setup();
    setup(day(9));
    await user.click(screen.getByRole('button', { name: t.awayYes }));
    expect(store().habits.h1?.pauses).toEqual([{ from: back(9), to: TODAY }]);
    expect(store().habits.h1?.lifecycle).toBe('active');
    expect(screen.queryByText(t.awayTitle(9))).not.toBeInTheDocument();
    const toast = useUIStore.getState().toast;
    expect(toast?.text).toBe(t.awayDone(9));
    const undo = toast?.actions?.find((a) => a.undo);
    act(() => undo?.onClick());
    expect(store().habits.h1?.pauses).toEqual([]);
    expect(screen.getByText(t.awayTitle(9))).toBeInTheDocument();
  });

  it('"Ghi từng ngày" gives the per-day card back for today, with focus on it, and "Để sau" hides both', async () => {
    const user = userEvent.setup();
    const { unmount } = setup(day(9));
    await user.click(screen.getByRole('button', { name: t.awayOneByOne }));
    expect(store().progress.awayDeclinedOn).toBe(TODAY);
    expect(screen.getByText(t.backfillYesterdayShort)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.backfillDone })).toHaveFocus();

    unmount();
    setup(day(9));
    const card = screen.getByRole('region', { name: t.awayTitle(9) });
    await user.click(within(card).getByRole('button', { name: t.backfillLater }));
    expect(screen.queryByText(t.awayTitle(9))).not.toBeInTheDocument();
    expect(screen.queryByText(t.backfillYesterdayShort)).not.toBeInTheDocument();
  });
});
