import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';

vi.mock('../store/persistence', () => ({ downloadRaw: vi.fn(async () => true) }));

// Lets one test break the styled primitives, to check the plain fallback.
const layoutControl = vi.hoisted(() => ({ broken: false }));
vi.mock('./Layout', async (importOriginal) => {
  const real = await importOriginal<typeof import('./Layout')>();
  return {
    ...real,
    Screen: (props: Parameters<typeof real.Screen>[0]) => {
      if (layoutControl.broken) throw new Error('primitive broke');
      return real.Screen(props);
    },
  };
});

import { vi as copy } from '../copy/vi';
import * as persistence from '../store/persistence';
import { ErrorBoundary } from './ErrorBoundary';

const crash = { on: true };
function Fragile() {
  if (crash.on) throw new Error('render failed');
  return <p>Ngày của bạn</p>;
}

function renderAt(path: string) {
  const location = memoryLocation({ path, record: true });
  render(
    <Router hook={location.hook}>
      <ErrorBoundary>
        <Fragile />
      </ErrorBoundary>
    </Router>,
  );
  return location;
}

const TITLE = 'Đã có lỗi khi hiển thị màn hình này. Dữ liệu của bạn không bị ảnh hưởng.';

beforeEach(() => {
  crash.on = true;
  layoutControl.broken = false;
  vi.clearAllMocks();
  // React reports caught render errors on the console; the boundary is the thing under test.
  vi.spyOn(console, 'error').mockImplementation(() => {});
});

afterEach(() => {
  vi.restoreAllMocks();
});

describe('ErrorBoundary', () => {
  it('renders its children when nothing fails', () => {
    crash.on = false;
    renderAt('/');
    expect(screen.getByText('Ngày của bạn')).toBeInTheDocument();
  });

  it('replaces a failed screen with the fallback', () => {
    renderAt('/settings');
    expect(screen.getByRole('heading', { level: 1, name: TITLE })).toHaveFocus();
    expect(screen.getByRole('button', { name: copy.status.errorBoundary.backToToday })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Tải dữ liệu gốc' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Mở Cài đặt' })).toBeInTheDocument();
  });

  it('"Mở Cài đặt" replaces the failed route with Cài đặt and renders again', async () => {
    const location = renderAt('/');
    crash.on = false;
    await userEvent.click(screen.getByRole('button', { name: copy.status.errorBoundary.openSettings }));
    await waitFor(() => expect(screen.getByText('Ngày của bạn')).toBeInTheDocument());
    expect(location.history).toEqual(['/settings']);
  });

  it('"Mở Cài đặt" on Cài đặt itself retries in place', async () => {
    const location = renderAt('/settings');
    crash.on = false;
    await userEvent.click(screen.getByRole('button', { name: copy.status.errorBoundary.openSettings }));
    expect(screen.getByText('Ngày của bạn')).toBeInTheDocument();
    expect(location.history).toEqual(['/settings']);
  });

  it('"Về mục Ngày" goes to Ngày and renders again', async () => {
    const location = renderAt('/settings');
    crash.on = false;
    await userEvent.click(screen.getByRole('button', { name: copy.status.errorBoundary.backToToday }));
    await waitFor(() => expect(screen.getByText('Ngày của bạn')).toBeInTheDocument());
    expect(location.history?.at(-1)).toBe('/');
  });

  it('"Về mục Ngày" on Ngày itself retries in place', async () => {
    renderAt('/');
    crash.on = false;
    await userEvent.click(screen.getByRole('button', { name: copy.status.errorBoundary.backToToday }));
    expect(screen.getByText('Ngày của bạn')).toBeInTheDocument();
  });

  it('offers the raw data', async () => {
    renderAt('/');
    await userEvent.click(screen.getByRole('button', { name: 'Tải dữ liệu gốc' }));
    expect(persistence.downloadRaw).toHaveBeenCalledTimes(1);
  });

  it('falls back to plain HTML when the styled primitives fail too', async () => {
    layoutControl.broken = true;
    const location = renderAt('/');
    expect(screen.getByRole('heading', { level: 1, name: TITLE })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Tải dữ liệu gốc' }));
    expect(persistence.downloadRaw).toHaveBeenCalledTimes(1);
    crash.on = false;
    await userEvent.click(screen.getByRole('button', { name: 'Mở Cài đặt' }));
    await waitFor(() => expect(screen.getByText('Ngày của bạn')).toBeInTheDocument());
    expect(location.history).toEqual(['/settings']);
  });

  it('outside the shell, shows the same fallback', () => {
    render(
      <Router hook={memoryLocation({ path: '/' }).hook}>
        <ErrorBoundary outsideShell>
          <Fragile />
        </ErrorBoundary>
      </Router>,
    );
    expect(screen.getByRole('heading', { level: 1, name: TITLE })).toHaveFocus();
    expect(screen.getByRole('button', { name: 'Mở Cài đặt' })).toBeInTheDocument();
  });
});
