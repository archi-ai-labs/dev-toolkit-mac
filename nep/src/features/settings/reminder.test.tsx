import { fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, habit, identity } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { useUIStore } from '../../store/uiStore';
import { TodayScreen } from '../today/TodayScreen';
import { ReminderScreen } from './ReminderScreen';
import { SettingsScreen } from './SettingsScreen';

const device = vi.hoisted(() => ({ exportFile: vi.fn(async () => 'downloaded' as const) }));
vi.mock('../../platform/device', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../../platform/device')>()),
  exportFile: device.exportFile,
}));
vi.mock('../../store/persistence', () => ({ exportBackup: vi.fn(), switchProfile: vi.fn(), wipeAll: vi.fn() }));
vi.mock('../wizard/start', () => ({
  useStartHabit: () => vi.fn(),
  useStartReanchor: () => vi.fn(),
  useResumeDraft: () => vi.fn(),
}));

const t = copy.settings.reminder;
const TODAY = '2026-10-22';
const NOW = new Date(2026, 9, 22, 7, 40);

/** Bed at 23:00; one habit started `age` days ago. */
function doc(age = 10): AppData {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Chuông báo thức reo', kind: 'event', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1380, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: addDays(TODAY, -age) })),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

function setup(ui: ReactNode, data: AppData, path = '/') {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  const location = memoryLocation({ path, record: true });
  render(<Router hook={location.hook}>{ui}</Router>);
  return location;
}

const store = () => useAppStore.getState().data;

beforeEach(() => {
  setFixedNow(NOW);
  device.exportFile.mockClear();
  useDraftStore.setState({ draft: null, stash: null });
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
});
afterEach(() => setFixedNow(null));

describe('T3b Nhắc ghi lại', () => {
  it('shows 30 minutes before bed until a time is set, and the row in Cài đặt says the time', async () => {
    const user = userEvent.setup();
    const location = setup(<SettingsScreen />, doc(), '/settings');
    expect(screen.getByRole('button', { name: t.row })).toHaveAccessibleDescription('22:30');
    await user.click(screen.getByRole('button', { name: t.row }));
    expect(location.history?.at(-1)).toBe('/settings/reminder');
  });

  it('keeps a new time, and adds a daily calendar event at it', async () => {
    const user = userEvent.setup();
    setup(<ReminderScreen />, doc(), '/settings/reminder');
    const time = screen.getByLabelText(t.time);
    expect(time).toHaveValue('22:30');
    expect(screen.getByText(t.beforeBed)).toBeInTheDocument();
    fireEvent.change(time, { target: { value: '21:15' } });
    expect(store().settings.reminderMin).toBe(21 * 60 + 15);

    await user.click(screen.getByRole('button', { name: t.calendar }));
    expect(device.exportFile).toHaveBeenCalledTimes(1);
    const [name, ics, type] = device.exportFile.mock.calls[0] as unknown as [string, string, string];
    expect(name).toBe(t.fileName);
    expect(type).toBe('text/calendar');
    expect(ics).toContain('DTSTART:20261022T211500');
    expect(ics).toContain('RRULE:FREQ=DAILY');
    expect(store().progress.reminderAskedOn).toBe(TODAY);
    expect(useUIStore.getState().toast?.text).toBe(t.made);
  });

  it('keeps the default time once it goes into the calendar', async () => {
    const user = userEvent.setup();
    setup(<ReminderScreen />, doc(), '/settings/reminder');
    await user.click(screen.getByRole('button', { name: t.calendar }));
    expect(store().settings.reminderMin).toBe(22 * 60 + 30);
  });
});

describe('T1 reminder card', () => {
  const card = () => screen.queryByRole('region', { name: copy.today.reminderAskTitle });

  it('asks once the first habit is three days old, and "Không cần" is kept', async () => {
    const user = userEvent.setup();
    setup(<TodayScreen />, doc(2));
    expect(card()).not.toBeInTheDocument();
    useAppStore.setState({ data: doc(3) });
    const shown = await screen.findByRole('region', { name: copy.today.reminderAskTitle });
    expect(within(shown).getByText(copy.today.reminderAskWhen('22:30', true))).toBeInTheDocument();
    await user.click(within(shown).getByRole('button', { name: copy.today.reminderAskNo }));
    expect(store().progress.reminderAskedOn).toBe(TODAY);
    expect(card()).not.toBeInTheDocument();
  });

  it('"Đặt giờ nhắc" opens Nhắc ghi lại', async () => {
    const user = userEvent.setup();
    const location = setup(<TodayScreen />, doc());
    await user.click(screen.getByRole('button', { name: copy.today.reminderAskYes }));
    expect(location.history?.at(-1)).toBe('/settings/reminder');
    expect(store().progress.reminderAskedOn).toBe(TODAY);
  });
});
