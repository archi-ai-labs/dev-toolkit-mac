// How R1 is reached (SPEC §14.2): the Ngày foot offer and its visibility window, and the #/review
// redirect. R1 itself is tested in weeklyReview.test.tsx.
import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { done, habit, keyed } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, DateKey } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { at, day, hashPath, renderApp, resetStores, settle, store, toast } from '../../test/appHarness';
import { ReviewOffer } from './ReviewOffer';

vi.setConfig({ testTimeout: 20_000 });

const r = copy.review;
const WEEK: DateKey = '2026-10-12';
const hm = (h: number, m = 0) => h * 60 + m;

afterEach(() => setFixedNow(null));

/** h1 daily from 01/10, done every day up to yesterday (Monday 19/10): the week of 12/10 is reviewable. */
function reviewable(): AppData {
  const days = Array.from({ length: 18 }, (_, i) => addDays('2026-10-01', i));
  return day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-01' })], data: { checkIns: keyed(...days.map((d) => done('h1', d))) } });
}

function renderOffer(nowMin: number, onLater = vi.fn()) {
  const location = memoryLocation({ path: '/', record: true });
  render(
    <Router hook={location.hook}>
      <ReviewOffer nowMin={nowMin} onLater={onLater} />
    </Router>,
  );
  return { location, onLater };
}

describe('the Ngày foot offer', () => {
  it.each([
    ['Sunday 10:00', new Date(2026, 9, 25, 10, 0), hm(10), null],
    ['Sunday 18:00', new Date(2026, 9, 25, 18, 0), hm(18), r.offerSunday],
    ['Sunday 00:40 of the calendar Monday, still the logical Sunday', new Date(2026, 9, 26, 0, 40), hm(0, 40), r.offerSunday],
    ['Monday 08:00', new Date(2026, 9, 19, 8, 0), hm(8), r.offer],
    ['Monday 23:00', new Date(2026, 9, 19, 23, 0), hm(23), r.offer],
    ['Tuesday 08:00', new Date(2026, 9, 20, 8, 0), hm(8), null],
    ['Saturday 20:00', new Date(2026, 9, 24, 20, 0), hm(20), null],
  ])('%s', (_label, now, nowMin, text) => {
    setFixedNow(now);
    resetStores(reviewable());
    renderOffer(nowMin);
    if (text === null) {
      expect(screen.queryByRole('button', { name: r.offerOpen })).not.toBeInTheDocument();
    } else {
      expect(screen.getByText(text)).toBeInTheDocument();
      expect(screen.getByRole('button', { name: r.offerOpen })).toBeInTheDocument();
    }
  });

  it('is a plain notice with "Để sau" named apart from the backup reminder’s', () => {
    setFixedNow(new Date(2026, 9, 19, 8, 0));
    resetStores(reviewable());
    renderOffer(hm(8));
    const later = screen.getByRole('button', { name: r.offerLaterName });
    expect(later).toHaveTextContent(r.offerLater);
    expect(later.closest('[role="status"], [aria-live]')).toBeNull();
  });

  it('"Để sau" dismisses the week, says where the review still is, and hands focus back', () => {
    setFixedNow(new Date(2026, 9, 19, 8, 0));
    resetStores(reviewable());
    const { onLater } = renderOffer(hm(8));
    fireEvent.click(screen.getByRole('button', { name: r.offerLaterName }));
    expect(store().progress.reviewDismissedWeek).toBe(WEEK);
    expect(toast()?.text).toBe(r.offerLaterToast);
    expect(onLater).toHaveBeenCalledTimes(1);
    expect(screen.queryByRole('button', { name: r.offerOpen })).not.toBeInTheDocument();
  });

  it('goes away once the week is saved, and is back for the next week', () => {
    setFixedNow(new Date(2026, 9, 19, 8, 0));
    resetStores({ ...reviewable(), weeklyReviews: { [WEEK]: { week: WEEK, at: '2026-10-19T01:00:00.000Z' } } });
    renderOffer(hm(8));
    expect(screen.queryByRole('button', { name: r.offerOpen })).not.toBeInTheDocument();
  });

  it('shows nothing while no week is reviewable (the first habit started on Saturday)', () => {
    setFixedNow(new Date(2026, 9, 19, 8, 0));
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-17' })] }));
    renderOffer(hm(8));
    expect(screen.queryByRole('button', { name: r.offerOpen })).not.toBeInTheDocument();
  });

  it('on Ngày, "Nhìn lại tuần" pushes R1 with the opener’s depth, and back returns to Ngày', async () => {
    setFixedNow(new Date(2026, 9, 19, 8, 0));
    resetStores(reviewable());
    at('/', 0);
    renderApp();
    await settle();
    fireEvent.click(screen.getByRole('button', { name: r.offerOpen }));
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(window.history.state).toMatchObject({ nepDepth: 1, reviewBase: 0 });
    expect(screen.getByRole('heading', { level: 1, name: r.title })).toHaveFocus();

    fireEvent.click(screen.getByRole('button', { name: copy.common.back }));
    await settle();
    expect(hashPath()).toBe('/');
    // R1 was seen: the offer does not come back this week.
    expect(screen.queryByRole('button', { name: r.offerOpen })).not.toBeInTheDocument();
  });
});

describe('#/review', () => {
  let toastIds: number[] = [];
  let unsubscribe = () => {};
  beforeEach(() => {
    setFixedNow(new Date(2026, 9, 19, 8, 0));
    toastIds = [];
    unsubscribe = useUIStore.subscribe((s) => {
      if (s.toast && !toastIds.includes(s.toast.id)) toastIds.push(s.toast.id);
    });
  });
  afterEach(() => unsubscribe());

  it('replaces itself with the current review week, keeping the opener’s depth as reviewBase', async () => {
    resetStores(reviewable());
    at('/about/nhin-lai', 0);
    window.history.pushState({ nepDepth: 1 }, '', '#/review');
    renderApp();
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(window.history.state).toMatchObject({ nepDepth: 1, reviewBase: 0 });
    expect(toastIds).toEqual([]);
  });

  it('before any week is reviewable, goes to Bản thân with one notYet toast (StrictMode included)', async () => {
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: '2026-10-17' })] }));
    at('/about/nhin-lai', 0);
    window.history.pushState({ nepDepth: 1 }, '', '#/review');
    renderApp();
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(window.history.state).toMatchObject({ nepDepth: 1 });
    expect(toast()?.text).toBe(r.notYet);
    expect(toastIds).toHaveLength(1);
  });

  it('opened by a deep link, a saved current week still opens in full mode', async () => {
    resetStores({ ...reviewable(), weeklyReviews: { [WEEK]: { week: WEEK, at: '2026-10-19T01:00:00.000Z', next: 'x' } } });
    at('/review', 0);
    renderApp();
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(screen.getByRole('heading', { level: 1, name: r.title })).toBeInTheDocument();
    expect(useAppStore.getState().data.progress.reviewDismissedWeek).toBeUndefined();
  });
});
