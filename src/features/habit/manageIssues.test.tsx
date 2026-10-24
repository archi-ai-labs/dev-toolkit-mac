// Chỉnh thói quen: the line under "Gắn sau việc khác" when the habit before this one is paused names
// that habit, so with several stacked habits the reader knows which one to resume.
import { render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, habit, identity } from '../../domain/__fixtures__/builders';
import type { AppData, Habit } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { ManagePage } from './ManagePage';

vi.mock('../wizard/start', () => ({ useStartReanchor: () => vi.fn() }));

const loop = copy.habit.loop;
const NOW = new Date(2026, 9, 22, 7, 40); // Thursday 22/10

const READ = habit('h1', { levels: [{ from: '2026-10-01', text: 'Mở sách, đọc 1 trang', reason: 'start' }] });
const WRITE: Habit = habit('h2', {
  anchor: { type: 'habit', id: 'h1' },
  levels: [{ from: '2026-10-01', text: 'Viết 1 dòng nhật ký', reason: 'start' }],
});

function show(read: Habit) {
  const data: AppData = appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, location: 'bàn ăn' })),
    habits: byId(read, WRITE),
  });
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  render(
    <Router hook={memoryLocation({ path: '/habit/h2/chinh' }).hook}>
      <ManagePage habit={WRITE} onPaused={() => {}} onRetire={() => {}} />
    </Router>,
  );
}

beforeEach(() => setFixedNow(NOW));
afterEach(() => setFixedNow(null));

describe('a paused anchor habit', () => {
  it('is named by its current level', () => {
    show({ ...READ, lifecycle: 'paused', pauses: [{ from: '2026-10-20' }] });
    expect(screen.getByText(loop.anchorPaused('Mở sách, đọc 1 trang'))).toBeInTheDocument();
    expect(loop.anchorPaused('Mở sách, đọc 1 trang')).toBe(
      '“Mở sách, đọc 1 trang” đang tạm dừng nên chưa có gì nhắc bạn bắt đầu thói quen này.',
    );
  });

  it('says nothing once the anchor runs again', () => {
    show(READ);
    expect(screen.queryByText(/đang tạm dừng/u)).not.toBeInTheDocument();
  });
});
