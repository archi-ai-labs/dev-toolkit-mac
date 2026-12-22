// A day with no habit yet, through the real <App /> and hash history: "+ Thói quen" opens the wizard over
// Ngày, and the old #/suggest link (once a sheet, SPEC §3) is replaced by #/.
import { fireEvent, render, screen } from '@testing-library/react';
import { StrictMode } from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { App } from '../../app/App';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, identity } from '../../domain/__fixtures__/builders';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useDraftStore } from '../../store/draftStore';
import { useUIStore } from '../../store/uiStore';
import { goBack, settle } from '../../test/appHarness';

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
const renderApp = () =>
  render(
    <StrictMode>
      <App />
    </StrictMode>,
  );

beforeEach(() => {
  setFixedNow(NOW);
  useAppStore.setState({ status: 'ready', profile: 'real', data: emptyDay(), undo: null, saveState: 'idle', storageKind: 'indexeddb' });
  useDraftStore.setState({ draft: null, stash: null });
  useUIStore.setState({ toast: null, insertion: null, expandedRuns: new Set() });
  // Ngày reached from Cài đặt.
  window.history.replaceState({ nepDepth: 0 }, '', '#/settings');
  window.history.pushState({ nepDepth: 1 }, '', '#/day');
});
afterEach(() => setFixedNow(null));

describe('"+ Thói quen" on a day with no habit yet', () => {
  it('starts the wizard after that entry, over Ngày', async () => {
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: copy.today.anchorMarkName('Pha cà phê') }));
    await settle(60);
    expect(hash()).toMatch(/^\/new\//);
    expect(useDraftStore.getState().draft?.anchor).toEqual({ type: 'entry', id: 'e1' });

    await goBack(60);
    expect(hash()).toBe('/day');
  });

  it('replaces the old #/suggest link with #/day', async () => {
    window.history.replaceState({ nepDepth: 1 }, '', '#/suggest');
    renderApp();
    await settle();
    expect(hash()).toBe('/day');
    expect(document.querySelector('dialog[open]')).toBeNull();
    // Replaced, not pushed: back leaves Ngày.
    await goBack();
    expect(hash()).toBe('/settings');
  });
});
