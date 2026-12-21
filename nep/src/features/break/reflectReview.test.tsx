// B3 Nhìn lại (SPEC §13.4 B3): what the next review counts, and the replacement hand-off, which is not
// a way out of the review.
import { fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { avoided, byId, entry, plan, planTask, slip } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, BreakPlan } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { at, day, hashPath, NOW, renderApp, resetStores, settle, store, TODAY, topDialog } from '../../test/appHarness';
import { PlanReflect } from './PlanReflect';

vi.setConfig({ testTimeout: 20_000 });
beforeEach(() => {
  setFixedNow(NOW);
  window.history.replaceState(null, '');
});
afterEach(() => setFixedNow(null));

const b = copy.breakPlan;
const rf = b.reflect;
const PHONE = 'Lướt điện thoại trên giường';

function badDay(plans: BreakPlan[]): AppData {
  const base = day();
  const phone = entry('phone', { label: PHONE, timeMin: 395, location: 'phòng ngủ', order: 1500, rating: '-' });
  return { ...base, entries: { ...base.entries, phone }, breakPlans: byId(...plans) };
}
const phonePlan = (over: Partial<BreakPlan> = {}): BreakPlan =>
  plan('p1', {
    entryId: 'phone',
    cue: { precedingEntryId: 'wake', feelings: ['tired'] },
    need: 'rest',
    invisible: [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ', { doneAt: '2026-10-16T12:00:00.000Z' })],
    ...over,
  });

describe('the next review starts where the last one was recorded', () => {
  // The last review was recorded at 12:30 UTC on its day; builders log avoidances at 12:{i} and slips at 13:00.
  const D = addDays(TODAY, -28);
  const reviewed = phonePlan({
    startDate: addDays(TODAY, -35),
    reviews: [{ on: D, at: `${D}T12:30:00.000Z` }],
    reviewOn: TODAY,
    events: [
      slip(addDays(D, -1), 'cũ'),
      avoided(D, 0),
      avoided(D, 45),
      slip(D, 'vừa ăn tối xong.'),
      avoided(addDays(D, 7)),
    ],
  });

  it('counts the avoidances and shows the slip notes logged later on the review day', () => {
    resetStores(badDay([reviewed]));
    const location = memoryLocation({ path: '/break/p1/reflect', record: true });
    render(
      <Router hook={location.hook}>
        <PlanReflect id="p1" />
      </Router>,
    );
    expect(screen.getByRole('heading', { level: 1, name: rf.titleLater })).toBeInTheDocument();
    expect(screen.getByText(rf.sinceLast(2))).toBeInTheDocument();
    expect(screen.getByText(/^Lúc lỡ làm: /u)).toHaveTextContent(/^Lúc lỡ làm: vừa ăn tối xong\.$/u);
  });
});

describe('Thêm thói quen thay thế on B3', () => {
  it('records nothing; backing out of the habit wizard returns to the review with its answers', async () => {
    const reviewOn = addDays(TODAY, -2);
    resetStores(badDay([phonePlan({ startDate: addDays(TODAY, -9), reviewOn, events: [avoided(addDays(TODAY, -3))] })]));
    at('/break/p1', 1);
    renderApp();
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.reviewOpen }));
    await settle();
    expect(hashPath()).toBe('/break/p1/reflect');
    fireEvent.click(screen.getByRole('radio', { name: rf.unsure }));
    fireEvent.click(screen.getByRole('radio', { name: rf.cueAnswers.less }));
    fireEvent.click(screen.getByRole('button', { name: b.sheet.replacementAdd }));
    await settle();
    expect(hashPath()).toBe('/new/behavior');
    expect(store().breakPlans.p1?.reviews).toEqual([]);

    fireEvent.click(screen.getByRole('button', { name: copy.common.back }));
    await settle();
    expect(hashPath()).toBe('/break/p1/reflect');
    expect(store().breakPlans.p1).toMatchObject({ reviews: [], reviewOn });
    expect(screen.getByRole('radio', { name: rf.unsure })).toBeChecked();
    expect(screen.getByRole('radio', { name: rf.cueAnswers.less })).toBeChecked();

    // The review is still the user's to finish, with the answers given before the hand-off.
    fireEvent.click(screen.getByRole('button', { name: rf.keep }));
    await settle();
    expect(hashPath()).toBe('/break/p1');
    expect(store().breakPlans.p1?.reviews).toEqual([{ on: TODAY, at: NOW.toISOString(), helped: 'unsure', cue: 'less' }]);
  });
});
