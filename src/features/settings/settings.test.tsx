import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { emptyData } from '../../domain/empty';
import { checkIn, makeData, makeHabit } from '../../domain/testFactories';
import type { AppData, OnboardingStep } from '../../domain/types';
import { makeBackup } from '../../domain/validation';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { ImportFlow } from './ImportFlow';
import { SettingsScreen } from './SettingsScreen';

const persistence = vi.hoisted(() => ({
  exportBackup: vi.fn(),
  switchProfile: vi.fn(),
  wipeAll: vi.fn(),
  replaceAll: vi.fn(),
}));
vi.mock('../../store/persistence', () => persistence);

const t = copy.settings;
const NOW = new Date('2026-10-22T10:00:00+07:00');
const realUserAgent = navigator.userAgent;

function load(data: AppData, profile: 'real' | 'demo' = 'real') {
  useAppStore.setState({ status: 'ready', profile, data, undo: null, saveState: 'idle' });
}

/** makeData() starts at the welcome step; most of these screens are used after onboarding. */
const onboarded = (data: AppData): AppData => ({ ...data, progress: { ...data.progress, onboardingStep: 'done' } });

const data = () => useAppStore.getState().data;
const toast = () => useUIStore.getState().toast?.text;

function renderAt(path: string, ui: ReactNode) {
  const location = memoryLocation({ path, record: true });
  const view = render(<Router hook={location.hook}>{ui}</Router>);
  return { ...view, location };
}

function setUserAgent(ua: string) {
  Object.defineProperty(window.navigator, 'userAgent', { value: ua, configurable: true });
}

beforeEach(() => {
  setFixedNow(NOW);
  Object.values(persistence).forEach((f) => f.mockReset());
  useUIStore.setState({ toast: null });
  load(onboarded(makeData()));
});

afterEach(() => {
  setFixedNow(null);
  setUserAgent(realUserAgent);
  Reflect.deleteProperty(window.navigator, 'vibrate');
});

describe('T3 Cài đặt', () => {
  it('has the groups in order, then the credit line', () => {
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByRole('heading', { level: 1, name: t.title })).toBeInTheDocument();
    expect(screen.getAllByRole('heading', { level: 2 }).map((h) => h.textContent)).toEqual([
      t.method.heading,
      t.look.heading,
      t.day.heading,
      t.data.heading,
      t.demo.heading,
      t.wipe.heading,
    ]);
    expect(screen.getByText(copy.about.credit)).toBeInTheDocument();
  });

  it('opens the method cards and the normal day', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/settings', <SettingsScreen />);
    await user.click(screen.getByRole('button', { name: t.method.about }));
    expect(location.history.at(-1)).toBe('/about');
    await user.click(screen.getByRole('button', { name: t.method.editDay }));
    expect(location.history.at(-1)).toBe('/edit-day');
  });

  it('writes the theme and the handedness', async () => {
    const user = userEvent.setup();
    renderAt('/settings', <SettingsScreen />);
    const theme = screen.getByRole('radiogroup', { name: t.look.theme });
    await user.click(within(theme).getByRole('radio', { name: t.look.themeOptions.dark }));
    expect(data().settings.theme).toBe('dark');
    const hand = screen.getByRole('radiogroup', { name: t.look.hand });
    await user.click(within(hand).getByRole('radio', { name: t.look.handOptions.left }));
    expect(data().settings.handedness).toBe('left');
    expect(screen.getByText(t.look.handHint)).toBeInTheDocument();
  });

  it('offers the haptics switch only where the device can vibrate', async () => {
    const user = userEvent.setup();
    const first = renderAt('/settings', <SettingsScreen />);
    expect(screen.queryByRole('switch', { name: t.look.haptics })).not.toBeInTheDocument();
    first.unmount();

    const vibrate = vi.fn();
    Object.defineProperty(window.navigator, 'vibrate', { value: vibrate, configurable: true });
    load(makeData({ settings: { haptics: false } }));
    renderAt('/settings', <SettingsScreen />);
    const toggle = screen.getByRole('switch', { name: t.look.haptics });
    expect(toggle).toHaveAttribute('aria-checked', 'false');
    await user.click(toggle);
    expect(data().settings.haptics).toBe(true);
    expect(vibrate).toHaveBeenCalled();
  });

  it('changes when a new day starts, and ignores a cleared field', () => {
    renderAt('/settings', <SettingsScreen />);
    const input = screen.getByLabelText(t.day.start);
    expect(input).toHaveValue('04:00');
    expect(input).toHaveAccessibleDescription(t.day.startHint);
    fireEvent.change(input, { target: { value: '05:30' } });
    expect(data().settings.dayStartMin).toBe(330);
    fireEvent.change(input, { target: { value: '' } });
    expect(data().settings.dayStartMin).toBe(330);
  });

  it.each([
    [undefined, t.data.lastBackupNever],
    ['2026-10-22T02:00:00.000Z', t.data.lastBackupToday],
    ['2026-10-19T02:00:00.000Z', t.data.lastBackupDaysAgo(3)],
  ])('says when the last backup was (%s)', (lastExportAt, when) => {
    const base = makeData();
    load({ ...base, progress: { ...base.progress, lastExportAt } });
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByText(t.data.lastBackup(when))).toBeInTheDocument();
  });

  it('backs up to a file and confirms with a toast', async () => {
    const user = userEvent.setup();
    persistence.exportBackup.mockResolvedValueOnce('downloaded').mockResolvedValueOnce('cancelled');
    renderAt('/settings', <SettingsScreen />);
    await user.click(screen.getByRole('button', { name: copy.common.exportBackup }));
    await waitFor(() => expect(toast()).toBe(t.data.backupDone));
    useUIStore.setState({ toast: null });
    await user.click(screen.getByRole('button', { name: copy.common.exportBackup }));
    await waitFor(() => expect(persistence.exportBackup).toHaveBeenCalledTimes(2));
    expect(toast()).toBeUndefined();
  });

  it('ties the handedness hint to its radiogroup', () => {
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByRole('radiogroup', { name: t.look.hand })).toHaveAccessibleDescription(t.look.handHint);
  });

  it('in the demo, says a backup holds the real data, and drops the demo\'s own last-backup line', async () => {
    const user = userEvent.setup();
    persistence.exportBackup.mockResolvedValueOnce('downloaded');
    load(onboarded(makeData()), 'demo');
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByText(t.data.demoNote)).toBeInTheDocument();
    expect(screen.queryByText(t.data.lastBackup(t.data.lastBackupNever))).not.toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: copy.common.exportBackup }));
    await waitFor(() => expect(toast()).toBe(t.data.backupDoneDemo));
  });

  it('outside the demo, shows when the last backup was made', () => {
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByText(t.data.lastBackup(t.data.lastBackupNever))).toBeInTheDocument();
    expect(screen.queryByText(t.data.demoNote)).not.toBeInTheDocument();
  });

  it('opens the import flow', async () => {
    const user = userEvent.setup();
    const { location } = renderAt('/settings', <SettingsScreen />);
    await user.click(screen.getByRole('button', { name: copy.common.importBackup }));
    expect(location.history.at(-1)).toBe('/settings/import');
  });

  it('shows no install steps on a desktop browser', () => {
    renderAt('/settings', <SettingsScreen />);
    expect(screen.queryByRole('heading', { name: t.data.installTitle })).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: t.data.iosTitle })).not.toBeInTheDocument();
  });

  it('on iPhone Safari, explains the separate storage and lists the steps', () => {
    setUserAgent('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Safari/604.1');
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByRole('heading', { level: 3, name: t.data.iosTitle })).toBeInTheDocument();
    expect(screen.getByText(t.data.iosBody)).toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: copy.common.exportBackup })).toHaveLength(2);
    expect(screen.getByRole('heading', { level: 3, name: t.data.installTitle })).toBeInTheDocument();
    expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual([...t.data.iosSteps]);
  });

  it('on Android, gives the browser menu step', () => {
    setUserAgent('Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 Chrome/140.0 Mobile Safari/537.36');
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByText(t.data.androidStep)).toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: t.data.iosTitle })).not.toBeInTheDocument();
  });

  it('says, outside the demo, that the real data stays untouched while the sample is shown', () => {
    renderAt('/settings', <SettingsScreen />);
    expect(screen.getByRole('button', { name: t.demo.enter })).toHaveAccessibleDescription(t.demo.note);
    cleanup();
    load(onboarded(makeData()), 'demo');
    renderAt('/settings', <SettingsScreen />);
    expect(screen.queryByText(t.demo.note)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: t.demo.exit })).not.toHaveAccessibleDescription();
  });

  it('switches into the demo and out of it', async () => {
    const user = userEvent.setup();
    persistence.switchProfile.mockResolvedValue(undefined);
    const { location, unmount } = renderAt('/settings', <SettingsScreen />);
    await user.click(screen.getByRole('button', { name: t.demo.enter }));
    expect(persistence.switchProfile).toHaveBeenCalledWith('demo');
    await waitFor(() => expect(location.history.at(-1)).toBe('/'));
    unmount();

    load(makeData(), 'demo');
    renderAt('/settings', <SettingsScreen />);
    await user.click(screen.getByRole('button', { name: t.demo.exit }));
    expect(persistence.switchProfile).toHaveBeenLastCalledWith('real');
  });

  it('wipes everything only after the dialog, then starts onboarding', async () => {
    const user = userEvent.setup();
    persistence.wipeAll.mockResolvedValue(undefined);
    const { location } = renderAt('/settings', <SettingsScreen />);
    await user.click(screen.getByRole('button', { name: t.wipe.open }));
    const dialog = screen.getByRole('dialog');
    expect(dialog).toHaveTextContent(t.wipe.title);
    expect(dialog).toHaveTextContent(t.wipe.body);
    await user.click(within(dialog).getByRole('button', { name: copy.common.cancel }));
    expect(persistence.wipeAll).not.toHaveBeenCalled();

    await user.click(screen.getByRole('button', { name: t.wipe.open }));
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: t.wipe.confirm }));
    expect(persistence.wipeAll).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(location.history.at(-1)).toBe('/onboarding'));
  });
});

// ---------------------------------------------------------------------------------------------

const BACKUP_DATA = makeData({
  habits: [makeHabit({ id: 'h1' })],
  checkIns: [checkIn('h1', '2026-10-18', 'done'), checkIn('h1', '2026-10-19', 'done')],
});
const backupJson = (data: AppData = BACKUP_DATA, format = 1) =>
  JSON.stringify({ ...makeBackup(data, '2026-10-20T03:00:00.000Z', '1.0.0'), format });

const fileInput = () => {
  const input = document.querySelector<HTMLInputElement>('input[type="file"]');
  if (!input) throw new Error('no file input');
  return input;
};

function chooseFile(text: string) {
  const file = new File([text], 'nep-sao-luu-2026-10-20.json', { type: 'application/json' });
  const input = fileInput();
  Object.defineProperty(input, 'files', { value: [file], configurable: true });
  fireEvent.change(input);
}

function startAt(step: OnboardingStep, base: AppData = makeData()) {
  load({ ...base, progress: { ...base.progress, onboardingStep: step } });
}

describe('T3a Khôi phục từ tệp', () => {
  it('accepts only .json files', () => {
    renderAt('/settings/import', <ImportFlow />);
    expect(fileInput()).toHaveAttribute('accept', 'application/json,.json');
    expect(screen.getByText(t.import.body)).toBeInTheDocument();
  });

  it('refuses a file that is not a backup', async () => {
    renderAt('/settings/import', <ImportFlow />);
    chooseFile('{"hello": 1}');
    expect(await screen.findByRole('alert')).toHaveTextContent(t.import.invalid);
    expect(screen.getByRole('button', { name: t.import.chooseOther })).toBeInTheDocument();
    chooseFile('not json');
    expect(await screen.findByRole('alert')).toHaveTextContent(t.import.invalid);
  });

  it('asks for an update when the backup is newer', async () => {
    renderAt('/settings/import', <ImportFlow />);
    chooseFile(backupJson(BACKUP_DATA, 2));
    expect(await screen.findByRole('alert')).toHaveTextContent(t.import.newer);
  });

  it('previews the counts, warns about replacing, and restores on confirm', async () => {
    const user = userEvent.setup();
    persistence.replaceAll.mockResolvedValue(undefined);
    const { location } = renderAt('/settings/import', <ImportFlow />);
    chooseFile(backupJson());
    expect(await screen.findByText(t.import.preview('20/10/2026', 3, 1, 2))).toBeInTheDocument();
    expect(screen.getByText(t.import.replaceNote)).toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.import.confirm }));
    expect(persistence.replaceAll).toHaveBeenCalledWith(expect.objectContaining({ habits: BACKUP_DATA.habits }));
    await waitFor(() => expect(location.history.at(-1)).toBe('/'));
    expect(toast()).toBe(t.import.done);
  });

  it('from the demo, says the real data is replaced and the demo is left', async () => {
    load(onboarded(makeData()), 'demo');
    renderAt('/settings/import', <ImportFlow />);
    chooseFile(backupJson());
    expect(await screen.findByText(t.import.replaceNoteDemo)).toBeInTheDocument();
    expect(screen.queryByText(t.import.replaceNote)).not.toBeInTheDocument();
  });

  it('goes back to choosing on "Hủy"', async () => {
    const user = userEvent.setup();
    renderAt('/settings/import', <ImportFlow />);
    chooseFile(backupJson());
    await screen.findByText(t.import.preview('20/10/2026', 3, 1, 2));
    await user.click(screen.getByRole('button', { name: copy.common.cancel }));
    expect(screen.getByRole('button', { name: t.import.choose })).toHaveFocus();
    expect(persistence.replaceAll).not.toHaveBeenCalled();
  });

  it('from a fresh onboarding: no replace warning, and onboarding is done after the import', async () => {
    const user = userEvent.setup();
    startAt('welcome', emptyData(NOW.toISOString()));
    const imported = { ...BACKUP_DATA, progress: { ...BACKUP_DATA.progress, onboardingStep: 'rate' as const } };
    persistence.replaceAll.mockImplementation(async (d: AppData) => load(d));
    const { location } = renderAt('/settings/import', <ImportFlow />);
    chooseFile(backupJson(imported));
    await screen.findByText(t.import.preview('20/10/2026', 3, 1, 2));
    expect(screen.queryByText(t.import.replaceNote)).not.toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: t.import.confirm }));
    await waitFor(() => expect(location.history.at(-1)).toBe('/'));
    expect(data().progress.onboardingStep).toBe('done');
    expect(data().habits).toEqual(BACKUP_DATA.habits);
  });

  it('keeps the preview reachable when the restore fails', async () => {
    const user = userEvent.setup();
    persistence.replaceAll.mockRejectedValue(new Error('quota'));
    renderAt('/settings/import', <ImportFlow />);
    chooseFile(backupJson());
    await screen.findByText(t.import.preview('20/10/2026', 3, 1, 2));
    await user.click(screen.getByRole('button', { name: t.import.confirm }));
    expect(await screen.findByRole('alert')).toHaveTextContent(t.import.failed);
    expect(screen.getByRole('button', { name: t.import.chooseOther })).toBeInTheDocument();
  });

  it('goes back to settings, or to onboarding before it is done', async () => {
    const user = userEvent.setup();
    const first = renderAt('/settings/import', <ImportFlow />);
    await user.click(screen.getByRole('button', { name: copy.common.back }));
    expect(first.location.history.at(-1)).toBe('/settings');
    first.unmount();

    startAt('welcome');
    const second = renderAt('/settings/import', <ImportFlow />);
    await user.click(screen.getByRole('button', { name: copy.common.back }));
    expect(second.location.history.at(-1)).toBe('/onboarding');
  });
});
