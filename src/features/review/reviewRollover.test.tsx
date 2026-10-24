// R1 left open across the logical Saturday -> Sunday rollover (SPEC §14.2 Window, §14.4 Xong), through
// the whole app: R1 keeps the week it opened on, and recordWeeklyReview's one-day grace lets it save.
import { act, fireEvent, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { vi as copy } from '../../copy/vi';
import { makeDemoData } from '../../domain/seed';
import { logicalToday } from '../../domain/time';
import type { DateKey } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { newId } from '../../platform/ids';
import { useAppStore } from '../../store/appStore';
import { at, hashPath, renderApp, resetStores, settle, store, toast } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

const r = copy.review;
/** Saturday 24/10 23:00: the review week is 12/10. */
const SATURDAY = new Date(2026, 9, 24, 23, 0);
/** Sunday 25/10 09:00, past the 04:00 day start: the review week is now 19/10. */
const SUNDAY = new Date(2026, 9, 25, 9, 0);
/** Monday 26/10 09:00: the grace day is over too. */
const MONDAY = new Date(2026, 9, 26, 9, 0);
const WEEK: DateKey = '2026-10-12';

afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

async function openThenRollOver(later = SUNDAY) {
  setFixedNow(SATURDAY);
  resetStores(makeDemoData(logicalToday(SATURDAY, 240), newId, SATURDAY.toISOString()));
  useAppStore.setState({ profile: 'demo' });
  at('/identities', 0);
  renderApp();
  await settle();
  fireEvent.click(screen.getByRole('button', { name: new RegExp(`^${copy.identities.reflect.topRow}`) }));
  await settle();
  expect(hashPath()).toBe(`/review/${WEEK}`);
  act(() => setFixedNow(later));
  await settle();
  // Still the full review of 12/10: the mode was fixed when R1 opened.
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(r.title);
}

describe('R1 open across the Saturday -> Sunday rollover', () => {
  it('saves a note typed after the rollover for the week R1 shows', async () => {
    await openThenRollOver();
    const hard = screen.getByRole('textbox', { name: r.hardLabel });
    fireEvent.change(hard, { target: { value: 'Hai tối về muộn' } });
    fireEvent.blur(hard);
    await settle();
    expect(store().weeklyReviews[WEEK]?.hard).toBe('Hai tối về muộn');
    expect(store().weeklyReviews['2026-10-19']).toBeUndefined();
  });

  it('records the week on Xong and says so', async () => {
    await openThenRollOver();
    fireEvent.click(screen.getByRole('button', { name: r.done }));
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(store().weeklyReviews[WEEK]).toBeDefined();
    expect(toast()?.text).toBe(r.saved);
  });

  it('left open into Monday, past the grace day: Xong says the review was not saved', async () => {
    await openThenRollOver(MONDAY);
    fireEvent.click(screen.getByRole('button', { name: r.done }));
    await settle();
    expect(hashPath()).toBe('/identities');
    expect(store().weeklyReviews[WEEK]).toBeUndefined();
    expect(toast()?.text).toBe(r.notSaved);
  });

  it('left open into Monday: a note typed and left says it was not saved, instead of vanishing', async () => {
    await openThenRollOver(MONDAY);
    const hard = screen.getByRole('textbox', { name: r.hardLabel });
    fireEvent.change(hard, { target: { value: 'Hai tối về muộn' } });
    fireEvent.blur(hard);
    await settle();
    expect(store().weeklyReviews[WEEK]).toBeUndefined();
    expect(toast()?.text).toBe(r.notSaved);
  });
});
