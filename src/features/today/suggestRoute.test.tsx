// "Gợi ý chỗ gắn" through the real <App /> and hash history: the sheet is a history entry (SPEC §3),
// and picking a row leaves that entry before the wizard opens.
import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { StrictMode } from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { App } from '../../app/App';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, identity } from '../../domain/__fixtures__/builders';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { useUIStore } from '../../store/uiStore';

const NOW = new Date(2026, 9, 22, 7, 40);

function emptyDay() {
  const base = appData();
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '=', location: 'bàn ăn' }),
      entry('e2', { label: 'Ăn sáng', timeMin: 435, order: 3000, rating: '+', location: 'bàn ăn' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
}

const hash = () => '/' + window.location.hash.replace(/^#?\/?/, '');
const openSheet = () => document.querySelector('dialog[open]');

async function settle(ms = 30) {
  await act(async () => {
    await new Promise((r) => setTimeout(r, ms));
  });
}

beforeEach(() => {
  setFixedNow(NOW);
  useAppStore.setState({ status: 'ready', profile: 'real', data: emptyDay(), undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  useDraftStore.setState({ draft: null, stash: null });
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
  // Ngày reached from Cài đặt.
  window.history.replaceState({ nepDepth: 0 }, '', '#/settings');
  window.history.pushState({ nepDepth: 1 }, '', '#/');
});
afterEach(() => setFixedNow(null));

describe('"Gợi ý chỗ gắn" sheet', () => {
  it('closes on browser back instead of leaving Ngày', async () => {
    render(
      <StrictMode>
        <App />
      </StrictMode>,
    );
    await settle();
    fireEvent.click(screen.getByRole('button', { name: copy.today.emptySuggest }));
    await settle();
    expect(hash()).toBe('/suggest');
    expect(openSheet()).not.toBeNull();

    act(() => window.history.back());
    await settle();
    expect(hash()).toBe('/');
    expect(openSheet()).toBeNull();
  });

  it('starts the wizard over Ngày, not over the sheet', async () => {
    render(
      <StrictMode>
        <App />
      </StrictMode>,
    );
    await settle();
    fireEvent.click(screen.getByRole('button', { name: copy.today.emptySuggest }));
    await settle();
    const sheet = screen.getByRole('dialog', { name: copy.today.suggestTitle });
    const row = within(sheet)
      .getAllByRole('button')
      .find((b) => b.textContent?.includes('Pha cà phê'));
    fireEvent.click(row as HTMLElement);
    await settle(60);
    expect(hash()).toMatch(/^\/new\//);

    // The entry under the wizard is Ngày itself: '/suggest' was popped first.
    act(() => window.history.back());
    await settle(60);
    expect(hash()).toBe('/');
  });
});
