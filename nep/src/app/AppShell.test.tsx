import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi as vitest } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi } from '../copy/vi';
import { askConfirm, useUIStore } from '../store/uiStore';
import { AppShell } from './AppShell';

// jsdom has no scrolling element; a stand-in records what the shell does to the page scroll.
const page = { scrollTop: 0 };
beforeEach(() => {
  page.scrollTop = 0;
  useUIStore.setState({ dayBase: 'today' });
  Object.defineProperty(document, 'scrollingElement', { configurable: true, get: () => page });
});
afterEach(() => {
  Reflect.deleteProperty(document, 'scrollingElement');
  useUIStore.setState({ toast: null, confirm: null });
});

function renderAt(path: string) {
  const location = memoryLocation({ path, record: true });
  render(
    <Router hook={location.hook}>
      <AppShell>
        <p>Content</p>
      </AppShell>
    </Router>,
  );
  return location;
}

const todayTab = () => screen.getByRole('link', { name: vi.common.tabs.today });

describe('AppShell today group', () => {
  it('shows the tab bar on /suggest, with Ngày current under the sheet', () => {
    renderAt('/suggest');
    expect(screen.getByRole('navigation')).toBeInTheDocument();
    expect(todayTab()).toHaveAttribute('aria-current', 'page');
  });

  it('keeps the timeline scroll when the suggestions sheet opens and closes', () => {
    const location = renderAt('/day');
    page.scrollTop = 640;
    act(() => location.navigate('/suggest'));
    expect(page.scrollTop).toBe(640);
    act(() => location.navigate('/day'));
    expect(page.scrollTop).toBe(640);
  });

  it('starts other screens at the top', () => {
    const location = renderAt('/suggest');
    page.scrollTop = 640;
    act(() => location.navigate('/settings'));
    expect(page.scrollTop).toBe(0);
  });

  it('treats the plan sheet as part of Ngày: tab bar shown, Ngày current, scroll kept', () => {
    const location = renderAt('/day');
    page.scrollTop = 640;
    act(() => location.navigate('/break/p1'));
    expect(page.scrollTop).toBe(640);
    expect(screen.getByRole('navigation')).toBeInTheDocument();
    expect(todayTab()).toHaveAttribute('aria-current', 'page');
    act(() => location.navigate('/day'));
    expect(page.scrollTop).toBe(640);
  });

  it('starts the break screens at the top, with no tab bar', () => {
    for (const path of ['/break/pick', '/break/new/e1/cue', '/break/p1/reflect', '/break/p1/edit/hide', '/break/p1/contract']) {
      const location = renderAt('/day');
      page.scrollTop = 640;
      act(() => location.navigate(path));
      expect(page.scrollTop).toBe(0);
      expect(screen.queryByRole('navigation')).not.toBeInTheDocument();
      cleanup();
    }
  });

  it('hides the tab bar off the tab routes', () => {
    renderAt('/habit/h1/edit');
    expect(screen.queryByRole('navigation')).not.toBeInTheDocument();
  });

  it('Ngày tapped on Ngày asks the day to move (todayJump), and stays on \'/\'', () => {
    const location = renderAt('/day');
    const before = useUIStore.getState().todayJump;
    fireEvent.click(todayTab());
    expect(useUIStore.getState().todayJump).toBe(before + 1);
    expect(location.history).toEqual(['/day']);
  });

  it('Ngày tapped elsewhere goes to \'/\' and asks nothing', () => {
    const location = renderAt('/settings');
    const before = useUIStore.getState().todayJump;
    fireEvent.click(todayTab());
    expect(location.history?.at(-1)).toBe('/day');
    expect(useUIStore.getState().todayJump).toBe(before);
  });
});

describe('AppShell when a screen fails to render', () => {
  const crash = { on: true };
  function Fragile() {
    if (crash.on) throw new Error('render failed');
    return <p>Content</p>;
  }
  function renderFailingAt(path: string) {
    const location = memoryLocation({ path, record: true });
    render(
      <Router hook={location.hook}>
        <AppShell>
          <Fragile />
        </AppShell>
      </Router>,
    );
    return location;
  }
  const fallbackTitle = () => screen.queryByRole('heading', { level: 1, name: vi.status.errorBoundary.title });

  beforeEach(() => {
    crash.on = true;
    // React reports caught render errors on the console; the boundary is the thing under test.
    vitest.spyOn(console, 'error').mockImplementation(() => {});
  });
  afterEach(() => {
    vitest.restoreAllMocks();
  });

  it('keeps the tab bar under the fallback, so the installed app opened on a broken Ngày is not stuck', () => {
    renderFailingAt('/day');
    expect(fallbackTitle()).toBeInTheDocument();
    expect(screen.getByRole('navigation')).toBeInTheDocument();
    expect(todayTab()).toHaveAttribute('aria-current', 'page');
  });

  it('a tab tap leaves the failed screen and clears the error', () => {
    const location = renderFailingAt('/day');
    crash.on = false;
    fireEvent.click(screen.getByRole('link', { name: vi.common.tabs.identities }));
    expect(location.history?.at(-1)).toBe('/identities');
    expect(screen.getByText('Content')).toBeInTheDocument();
    expect(fallbackTitle()).not.toBeInTheDocument();
  });

  it('"Mở Cài đặt" opens Cài đặt, with the tab bar', () => {
    const location = renderFailingAt('/day');
    crash.on = false;
    fireEvent.click(screen.getByRole('button', { name: vi.status.errorBoundary.openSettings }));
    expect(location.history).toEqual(['/settings']);
    expect(screen.getByText('Content')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: vi.common.tabs.settings })).toHaveAttribute('aria-current', 'page');
  });
});

describe('AppShell hosts', () => {
  it('renders confirms requested with askConfirm', () => {
    renderAt('/day');
    act(() => {
      askConfirm({ title: vi.common.cancel, actions: [{ label: vi.common.keep, onClick: () => {} }] });
    });
    expect(screen.getByRole('dialog', { name: vi.common.cancel })).toHaveAttribute('open');
  });
});
