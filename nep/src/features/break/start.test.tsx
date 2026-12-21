// useStartBreak with a plan draft left for another entry that can no longer take a plan: nothing to go
// back to, so the wizard opens without "Bỏ kế hoạch đang làm dở?" (the dialog itself: planWizard.test);
// one whose entry was only re-rated still asks.
import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { StrictMode } from 'react';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { Router } from 'wouter';
import { useHashLocation } from 'wouter/use-hash-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, plan } from '../../domain/__fixtures__/builders';
import { newBreakDraft } from '../../domain/breakDraft';
import type { AppData, BreakDraft } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useBreakDraftStore } from '../../store/breakDraftStore';
import { useUIStore } from '../../store/uiStore';
import { ConfirmHost } from '../../ui/Overlay';
import { useStartBreak } from './start';

const NOW = new Date(2026, 9, 22, 7, 40);

/** Thức dậy, two '−' entries (e2, e4), Đi ngủ. */
function day(over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 360, order: 1000, rating: '=' }),
      entry('e2', { label: 'Lướt điện thoại trên giường', timeMin: 392, order: 2000, rating: '-' }),
      entry('e4', { label: 'Xem YouTube trên sofa', timeMin: 1200, order: 3000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

/** A draft with typed content for e4, made while e4 could still take a plan. */
const e4Draft = (): BreakDraft => ({ ...newBreakDraft(day(), 'e4', NOW.toISOString()), block: ['Tắt tự động phát tập tiếp theo'] });

function Shell() {
  const startBreak = useStartBreak();
  return (
    <>
      <button type="button" onClick={() => startBreak('e2')}>
        start-e2
      </button>
      <ConfirmHost />
    </>
  );
}

function setup(data: AppData, draft: BreakDraft) {
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle' });
  useBreakDraftStore.setState({ draft });
  window.history.replaceState({ nepDepth: 0 }, '', '#/');
  render(
    <StrictMode>
      <Router hook={useHashLocation}>
        <Shell />
      </Router>
    </StrictMode>,
  );
}

const hash = () => '/' + window.location.hash.replace(/^#?\/?/, '');

beforeEach(() => {
  setFixedNow(NOW);
  useUIStore.setState({ toast: null, confirm: null });
});
afterEach(() => {
  setFixedNow(null);
  useBreakDraftStore.setState({ draft: null });
});

describe('a draft for another entry that can no longer take a plan', () => {
  const e4 = day().entries.e4;
  if (!e4) throw new Error('no e4');
  const cases: [string, AppData][] = [
    ['archived since', day({ entries: { ...day().entries, e4: { ...e4, archivedAt: '2026-10-22T00:30:00.000Z' } } })],
    ['given a plan in another tab', day({ breakPlans: byId(plan('p1', { entryId: 'e4' })) })],
    ['not in this document (another profile)', day({ entries: Object.fromEntries(Object.entries(day().entries).filter(([id]) => id !== 'e4')) })],
  ];
  it.each(cases)('%s: is dropped, and the wizard opens without asking', async (_name, data) => {
    setup(data, e4Draft());
    await userEvent.click(screen.getByRole('button', { name: 'start-e2' }));
    expect(useUIStore.getState().confirm).toBeNull();
    expect(hash()).toBe('/break/new/e2/cue');
    expect(useBreakDraftStore.getState().draft).toMatchObject({ entryId: 'e2', block: [] });
  });
});

// Only re-rated: setting the − back on its entry sheet ("Làm tiếp" lands there) reopens the same draft.
it('a draft whose entry was only re-rated is still asked about, and kept until Bỏ', async () => {
  const e4 = day().entries.e4;
  if (!e4) throw new Error('no e4');
  setup(day({ entries: { ...day().entries, e4: { ...e4, rating: '=' } } }), e4Draft());
  await userEvent.click(screen.getByRole('button', { name: 'start-e2' }));
  expect(useUIStore.getState().confirm?.title).toBe(copy.breakPlan.closeTitle);
  expect(hash()).toBe('/');
  expect(useBreakDraftStore.getState().draft).toMatchObject({ entryId: 'e4', block: ['Tắt tự động phát tập tiếp theo'] });
});
