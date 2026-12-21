import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';

vi.mock('../store/persistence', () => ({
  downloadRaw: vi.fn(async () => true),
  replaceAll: vi.fn(async () => {}),
  retryLoad: vi.fn(async () => {}),
  startFresh: vi.fn(async () => {}),
  useReadOnlyReason: vi.fn(() => 'newer'),
}));
vi.mock('../platform/device', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../platform/device')>()),
  reloadPage: vi.fn(),
}));

import { MAX_BACKUP_BYTES } from '../config';
import { vi as copy } from '../copy/vi';
import { emptyData } from '../domain/empty';
import { makeBackup } from '../domain/validation';
import * as device from '../platform/device';
import { useAppStore } from '../store/appStore';
import * as persistence from '../store/persistence';
import { useUIStore } from '../store/uiStore';
import { LoadingLine, ReadOnlyScreen, RecoveryScreen } from './StatusScreens';

function inRouter(ui: ReactNode, path = '/') {
  const location = memoryLocation({ path, record: true });
  render(<Router hook={location.hook}>{ui}</Router>);
  return location;
}

const backupFile = (body: string) => new File([body], 'nep-sao-luu-2026-10-20.json', { type: 'application/json' });

function fileInputOf(): HTMLInputElement {
  const input = document.querySelector<HTMLInputElement>('input[type="file"]');
  if (!input) throw new Error('no file input');
  return input;
}

function validBackup(): string {
  const data = emptyData('2026-10-01T00:00:00.000Z');
  data.progress.onboardingStep = 'done';
  data.entries = {
    e1: {
      id: 'e1',
      order: 1000,
      role: 'wake',
      label: 'Thức dậy',
      kind: 'action',
      timeMin: 390,
      schedule: { kind: 'daily' },
      rating: null,
      createdAt: '2026-10-01T00:00:00.000Z',
      updatedAt: '2026-10-01T00:00:00.000Z',
    },
  };
  return JSON.stringify(makeBackup(data, '2026-10-20T08:00:00.000Z', '0.1.0'));
}

beforeEach(() => {
  vi.clearAllMocks();
  useUIStore.setState({ toast: null, updateReady: null });
  // A corrupt value is held: the usual recovery case.
  useAppStore.setState({ status: 'recovery', corruptRaw: '{"rev":' });
});

afterEach(() => {
  vi.restoreAllMocks();
});

describe('LoadingLine', () => {
  it('shows the slow-hydrate line as a status', () => {
    render(<LoadingLine text="Đang mở dữ liệu trên máy…" />);
    expect(screen.getByRole('status')).toHaveTextContent('Đang mở dữ liệu trên máy…');
  });
});

describe('RecoveryScreen', () => {
  it('explains the state and focuses its heading', () => {
    inRouter(<RecoveryScreen />);
    const h1 = screen.getByRole('heading', { level: 1, name: 'Không đọc được dữ liệu đã lưu' });
    expect(h1).toHaveFocus();
    expect(screen.getByText(copy.status.recovery.body)).toBeInTheDocument();
    for (const name of ['Tải dữ liệu gốc', 'Khôi phục từ tệp', 'Bắt đầu lại']) {
      expect(screen.getByRole('button', { name })).toBeInTheDocument();
    }
  });

  it('downloads the raw value', async () => {
    inRouter(<RecoveryScreen />);
    await userEvent.click(screen.getByRole('button', { name: 'Tải dữ liệu gốc' }));
    expect(persistence.downloadRaw).toHaveBeenCalledTimes(1);
  });

  it('says so when there is nothing to download', async () => {
    vi.mocked(persistence.downloadRaw).mockResolvedValueOnce(false);
    inRouter(<RecoveryScreen />);
    await userEvent.click(screen.getByRole('button', { name: 'Tải dữ liệu gốc' }));
    expect(await screen.findByText('Không còn dữ liệu gốc nào để tải về.')).toBeInTheDocument();
  });

  it('rejects a file that is not a backup, and offers another pick', async () => {
    inRouter(<RecoveryScreen />);
    const input = document.querySelector<HTMLInputElement>('input[type="file"]');
    if (!input) throw new Error('no file input');
    await userEvent.upload(input, backupFile('{"hello":1}'));
    expect(await screen.findByRole('alert')).toHaveTextContent(copy.status.restore.invalid);
    expect(screen.getByRole('button', { name: 'Chọn tệp khác' })).toBeInTheDocument();
    expect(persistence.replaceAll).not.toHaveBeenCalled();
  });

  it('previews a valid backup and restores it on confirm', async () => {
    const location = inRouter(<RecoveryScreen />, '/settings');
    const input = document.querySelector<HTMLInputElement>('input[type="file"]');
    if (!input) throw new Error('no file input');
    await userEvent.upload(input, backupFile(validBackup()));
    expect(
      await screen.findByText('Bản sao lưu ngày 20/10/2026: 1 việc trong ngày, 0 thói quen, 0 lần đã làm.'),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Khôi phục' }));
    await waitFor(() => expect(persistence.replaceAll).toHaveBeenCalledTimes(1));
    expect(vi.mocked(persistence.replaceAll).mock.calls[0]?.[0].entries.e1?.label).toBe('Thức dậy');
    expect(useUIStore.getState().toast?.text).toBe('Đã khôi phục dữ liệu.');
    await waitFor(() => expect(location.history?.at(-1)).toBe('/'));
  });

  it('cancels a previewed restore', async () => {
    inRouter(<RecoveryScreen />);
    const input = document.querySelector<HTMLInputElement>('input[type="file"]');
    if (!input) throw new Error('no file input');
    await userEvent.upload(input, backupFile(validBackup()));
    await userEvent.click(await screen.findByRole('button', { name: 'Hủy' }));
    expect(screen.getByRole('button', { name: 'Khôi phục từ tệp' })).toBeInTheDocument();
    expect(persistence.replaceAll).not.toHaveBeenCalled();
  });

  it('refuses a file larger than any backup without reading it', async () => {
    inRouter(<RecoveryScreen />);
    const file = backupFile(validBackup());
    Object.defineProperty(file, 'size', { value: MAX_BACKUP_BYTES + 1 });
    const read = vi.spyOn(file, 'text');
    await userEvent.upload(fileInputOf(), file);
    expect(await screen.findByRole('alert')).toHaveTextContent(copy.status.restore.invalid);
    expect(read).not.toHaveBeenCalled();
    expect(persistence.replaceAll).not.toHaveBeenCalled();
  });

  it('asks before starting over, and does nothing on "Hủy"', async () => {
    inRouter(<RecoveryScreen />);
    await userEvent.click(screen.getByRole('button', { name: 'Bắt đầu lại' }));
    const dialog = screen.getByRole('dialog');
    expect(dialog).toHaveTextContent(copy.status.recovery.startOver.title);
    expect(dialog).toHaveTextContent(copy.status.recovery.startOver.body);
    await userEvent.click(within(dialog).getByRole('button', { name: 'Hủy' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(persistence.startFresh).not.toHaveBeenCalled();
  });

  it('starts over once confirmed', async () => {
    const location = inRouter(<RecoveryScreen />);
    await userEvent.click(screen.getByRole('button', { name: 'Bắt đầu lại' }));
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Bắt đầu lại' }));
    expect(persistence.startFresh).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(location.history?.at(-1)).toBe('/onboarding'));
  });

  it('says so when starting over was refused, and keeps the screen', async () => {
    vi.mocked(persistence.startFresh).mockRejectedValueOnce(new Error('snapshot failed'));
    const location = inRouter(<RecoveryScreen />);
    await userEvent.click(screen.getByRole('button', { name: 'Bắt đầu lại' }));
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Bắt đầu lại' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Chưa bắt đầu lại được. Dữ liệu gốc vẫn được giữ nguyên.');
    expect(location.history?.at(-1)).toBe('/');
    expect(screen.getByRole('button', { name: 'Bắt đầu lại' })).toBeEnabled();
  });

  it('offers no retry when a corrupt value was read', () => {
    inRouter(<RecoveryScreen />);
    expect(screen.queryByRole('button', { name: 'Thử lại' })).toBeNull();
  });

  describe('when storage could not be read at all', () => {
    beforeEach(() => useAppStore.setState({ corruptRaw: undefined }));

    it('offers "Thử lại" first', () => {
      inRouter(<RecoveryScreen />);
      const names = screen.getAllByRole('button').map((b) => b.textContent);
      expect(names).toEqual(['Thử lại', 'Tải dữ liệu gốc', 'Khôi phục từ tệp', 'Bắt đầu lại']);
    });

    it('tries again, and says so when storage still does not answer', async () => {
      inRouter(<RecoveryScreen />);
      await userEvent.click(screen.getByRole('button', { name: 'Thử lại' }));
      expect(persistence.retryLoad).toHaveBeenCalledTimes(1);
      expect(await screen.findByRole('status')).toHaveTextContent('Vẫn chưa đọc được dữ liệu đã lưu.');
    });

    it('says nothing when the retry loaded the data', async () => {
      vi.mocked(persistence.retryLoad).mockImplementationOnce(async () => {
        useAppStore.setState({ status: 'ready' });
      });
      inRouter(<RecoveryScreen />);
      await userEvent.click(screen.getByRole('button', { name: 'Thử lại' }));
      await waitFor(() => expect(persistence.retryLoad).toHaveBeenCalledTimes(1));
      expect(screen.queryByText(/Vẫn chưa đọc được/)).toBeNull();
    });
  });
});

describe('ReadOnlyScreen', () => {
  it('reloads into the waiting version when one is ready', async () => {
    const update = vi.fn();
    useUIStore.setState({ updateReady: update });
    inRouter(<ReadOnlyScreen />);
    expect(
      screen.getByRole('heading', { level: 1, name: 'Đã có phiên bản mới của ứng dụng. Tải lại để tiếp tục.' }),
    ).toHaveFocus();
    await userEvent.click(screen.getByRole('button', { name: 'Tải lại' }));
    expect(update).toHaveBeenCalledTimes(1);
    expect(device.reloadPage).not.toHaveBeenCalled();
  });

  it('plainly reloads otherwise', async () => {
    inRouter(<ReadOnlyScreen />);
    await userEvent.click(screen.getByRole('button', { name: 'Tải lại' }));
    expect(device.reloadPage).toHaveBeenCalledTimes(1);
  });

  it('says the data moved, not that a new version came, when another window moved it', async () => {
    vi.mocked(persistence.useReadOnlyReason).mockReturnValue('moved');
    try {
      inRouter(<ReadOnlyScreen />);
      expect(screen.getByRole('heading', { level: 1, name: copy.status.readOnly.moved })).toHaveFocus();
      expect(screen.queryByText(copy.status.readOnly.title)).toBeNull();
      await userEvent.click(screen.getByRole('button', { name: 'Tải lại' }));
      expect(device.reloadPage).toHaveBeenCalledTimes(1);
    } finally {
      vi.mocked(persistence.useReadOnlyReason).mockReturnValue('newer');
    }
  });
});
