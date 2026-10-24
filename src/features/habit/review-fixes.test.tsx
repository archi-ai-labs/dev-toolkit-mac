// Regression tests: undo-bound toasts, focus when a pressed control goes away, a prep left on a
// deleted entry, and the cue line under the habit sheet's title.
import { act, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, done, entry, habit, identity, keyed, missed } from '../../domain/__fixtures__/builders';
import { ackRhythm } from '../../domain/commands';
import type { AppData, CheckIn, Habit } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { apply, useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { HabitSheet } from './HabitSheet';

vi.mock('../wizard/start', () => ({ useStartHabit: () => vi.fn(), useStartReanchor: () => vi.fn() }));

const h = copy.habit;
const NOW = new Date(2026, 9, 22, 7, 40); // Thursday 22/10

function day(over: { habits?: Habit[]; checkIns?: CheckIn[] } = {}): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000 }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, location: 'bàn ăn' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, location: 'bàn ăn' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000 }),
    ),
    habits: byId(...(over.habits ?? [habit('h1', { startDate: '2026-10-15' })])),
    checkIns: keyed(...(over.checkIns ?? [])),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

const WEEK = [done('h1', '2026-10-15'), done('h1', '2026-10-16'), done('h1', '2026-10-17'), missed('h1', '2026-10-18'), done('h1', '2026-10-19')];

function openSheet(data: AppData, status: 'ready' | 'readOnly' = 'ready') {
  useAppStore.setState({ status, profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  const location = memoryLocation({ path: '/habit/h1', record: true });
  render(
    <Router hook={location.hook}>
      <HabitSheet id="h1" onClose={() => {}} />
    </Router>,
  );
  return screen.getByRole('dialog');
}

const store = () => useAppStore.getState().data;
/** Opens a page of the sheet from its item on the main page. */
const openPage = (page: keyof typeof h.sheet.pages) => userEvent.click(screen.getByRole('link', { name: h.sheet.pages[page] }));
const toast = () => useUIStore.getState().toast;
const todayHeading = () => screen.getByRole('heading', { level: 3, name: h.today.heading });

beforeEach(() => {
  setFixedNow(NOW);
  useUIStore.setState({ toast: null, insertion: null, confirm: null });
});
afterEach(() => setFixedNow(null));

describe('"Hoàn tác" is tied to the undo snapshot', () => {
  it('the check-off toast offers it, and an unlabelled change takes it away', async () => {
    openSheet(day({ checkIns: [...WEEK, done('h1', '2026-10-20'), done('h1', '2026-10-21')] }));
    await userEvent.click(screen.getByRole('button', { name: h.today.markDone }));
    expect(toast()?.actions).toEqual([expect.objectContaining({ label: copy.common.undo, undo: true })]);

    act(() => {
      apply(ackRhythm, { habitId: 'h1' });
    });
    expect(useAppStore.getState().undo).toBeNull();
    expect(toast()).toBeNull();
  });

  it('the retire toast offers it the same way', async () => {
    openSheet(day({ checkIns: WEEK }));
    await openPage('chinh');
    await userEvent.click(screen.getByRole('button', { name: h.actions.retire }));
    const dialog = screen.getByRole('dialog', { name: h.retireDialog.title('đọc sách') });
    await userEvent.click(within(dialog).getByRole('button', { name: h.retireDialog.confirm }));
    expect(toast()?.actions).toEqual([expect.objectContaining({ label: copy.common.undo, undo: true })]);
  });
});

describe('focus stays in the sheet when the pressed control goes away', () => {
  it('"Đã làm" and "Bỏ đánh dấu" leave focus on "Hôm nay"', async () => {
    const sheet = openSheet(day({ checkIns: [...WEEK, done('h1', '2026-10-20'), done('h1', '2026-10-21')] }));
    await userEvent.click(within(sheet).getByRole('button', { name: h.today.markDone }));
    expect(store().checkIns['h1|2026-10-22']?.status).toBe('done');
    expect(todayHeading()).toHaveFocus();

    await userEvent.click(within(sheet).getByRole('button', { name: h.today.unmark }));
    expect(store().checkIns['h1|2026-10-22']).toBeUndefined();
    expect(todayHeading()).toHaveFocus();
  });

  it('a rest reason leaves focus on "Hôm nay"', async () => {
    const sheet = openSheet(day({ checkIns: WEEK }));
    await userEvent.click(within(sheet).getByRole('button', { name: h.today.rest }));
    await userEvent.click(within(sheet).getByRole('button', { name: h.today.restReasons.sick }));
    expect(store().checkIns['h1|2026-10-22']?.status).toBe('skipped');
    expect(todayHeading()).toHaveFocus();
  });

  it('"Giữ nguyên, hôm nay tôi làm" in the amber block leaves focus on "Hôm nay"', async () => {
    openSheet(day({ checkIns: [...WEEK, missed('h1', '2026-10-20'), missed('h1', '2026-10-21')] }));
    await userEvent.click(screen.getByRole('button', { name: h.missedTwice.keep }));
    expect(screen.queryByText(h.missedTwice.text)).not.toBeInTheDocument();
    expect(todayHeading()).toHaveFocus();
  });

  it('pausing from the amber block or from Chỉnh thói quen leaves focus on "Hôm nay"', async () => {
    openSheet(day({ checkIns: [...WEEK, missed('h1', '2026-10-20'), missed('h1', '2026-10-21')] }));
    const block = screen.getByText(h.missedTwice.text).closest('div[class]')?.parentElement as HTMLElement;
    await userEvent.click(within(block).getByRole('button', { name: h.missedTwice.pause }));
    const dialog = screen.getByRole('dialog', { name: h.pauseDialog.title });
    await userEvent.click(within(dialog).getByRole('button', { name: h.pauseDialog.confirm }));
    expect(store().habits.h1?.lifecycle).toBe('paused');
    expect(todayHeading()).toHaveFocus();

    await userEvent.click(screen.getByRole('button', { name: h.today.resume }));
    expect(store().habits.h1?.lifecycle).toBe('active');
    expect(todayHeading()).toHaveFocus();

    // Chỉnh thói quen's "Tạm dừng" goes back to the main page, where "Tiếp tục" now is.
    await openPage('chinh');
    await userEvent.click(screen.getByRole('button', { name: h.actions.pause }));
    const again = screen.getByRole('dialog', { name: h.pauseDialog.title });
    await userEvent.click(within(again).getByRole('button', { name: h.pauseDialog.confirm }));
    expect(screen.getByRole('button', { name: h.today.resume })).toBeInTheDocument();
    expect(todayHeading()).toHaveFocus();
  });
});

describe('a prep left on a deleted entry', () => {
  const stale = (): AppData => {
    const data = day({
      habits: [
        habit('h1', {
          startDate: '2026-10-15',
          anchor: { type: 'entry', id: 'e2' },
          laws: { easy: { prep: 'Để sẵn sổ trên bàn', attachToEntryId: 'e1' } },
        }),
      ],
    });
    data.entries.e1 = { ...data.entries.e1!, archivedAt: '2026-10-22T00:10:00.000Z' };
    return data;
  };

  it('is not shown as a daily line, and another lever still saves (the prep becomes a one-time task)', async () => {
    const sheet = openSheet(stale());
    await openPage('meo');
    expect(within(sheet).queryByText(h.levers.prepAfter('Pha cà phê'))).not.toBeInTheDocument();

    await userEvent.click(within(sheet).getByRole('button', { name: h.levers.addFor('thỏa mãn') }));
    await userEvent.type(within(sheet).getByRole('textbox', { name: h.levers.satisfyingField }), 'Gạch chân câu hay');
    await userEvent.click(within(sheet).getByRole('button', { name: copy.common.save }));
    const saved = store().habits.h1;
    expect(saved?.laws.satisfying).toEqual({ reward: 'Gạch chân câu hay' });
    expect(saved?.laws.easy?.attachToEntryId).toBeUndefined();
    expect(saved?.tasks.map((t) => t.text)).toEqual(['Để sẵn sổ trên bàn']);
  });

  it('the motive saves too', async () => {
    const sheet = openSheet(stale());
    await openPage('meo');
    await userEvent.click(within(sheet).getByRole('button', { name: h.levers.addFor('mong muốn') }));
    await userEvent.type(within(sheet).getByRole('textbox', { name: h.levers.motiveField }), 'Thư thả{Enter}');
    expect(store().habits.h1?.laws.motive).toBe('Thư thả');
    expect(store().habits.h1?.laws.easy?.attachToEntryId).toBeUndefined();
  });
});

describe('a lever save that is refused says so', () => {
  it('keeps the editor open with a toast', async () => {
    const sheet = openSheet(day({ checkIns: WEEK }), 'readOnly');
    await openPage('meo');
    await userEvent.click(within(sheet).getByRole('button', { name: h.levers.addFor('mong muốn') }));
    await userEvent.type(within(sheet).getByRole('textbox', { name: h.levers.motiveField }), 'Thư thả{Enter}');
    expect(toast()?.text).toBe(h.levers.saveFailed);
    expect(within(sheet).getByRole('textbox', { name: h.levers.motiveField })).toBeInTheDocument();
  });
});

describe('the cue line under the title', () => {
  it('is when and where; the Dễ thấy setup is not spliced after "thấy"', async () => {
    openSheet(day({ habits: [habit('h1', { startDate: '2026-10-15', laws: { obvious: { cue: 'Đặt sách lên bàn ăn từ tối hôm trước' } } })] }));
    expect(screen.getByText('Sau khi pha cà phê, ở bàn ăn')).toBeInTheDocument();
    expect(screen.queryByText(/thấy đặt sách/)).not.toBeInTheDocument();
    // The setup keeps its own row under Mẹo cho dễ làm.
    await openPage('meo');
    expect(screen.getByText('Đặt sách lên bàn ăn từ tối hôm trước')).toBeInTheDocument();
  });
});
