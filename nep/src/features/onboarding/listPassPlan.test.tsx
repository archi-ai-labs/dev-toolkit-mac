import { act, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { Router } from 'wouter';
import { memoryLocation } from 'wouter/memory-location';
import { vi as copy } from '../../copy/vi';
import { appData, byId, entry, plan } from '../../domain/__fixtures__/builders';
import type { AppData } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { revertUndo, useAppStore } from '../../store/appStore';
import { useUIStore } from '../../store/uiStore';
import { ListPass } from './ListPass';

const PHONE = 'Lướt điện thoại trên giường';

function setup(withPlan: boolean) {
  const base = appData();
  const data: AppData = appData({
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000, rating: '=' }),
      entry('phone', { label: PHONE, timeMin: 395, order: 2000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    breakPlans: withPlan ? byId(plan('p1', { entryId: 'phone', startDate: '2026-10-16' })) : {},
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
  });
  useAppStore.setState({ status: 'ready', profile: 'real', data, undo: null, saveState: 'idle' });
  useUIStore.setState({ toast: null });
  const location = memoryLocation({ path: '/edit-day', record: true });
  render(
    <Router hook={location.hook}>
      <ListPass mode="editDay" />
    </Router>,
  );
}

const state = () => useAppStore.getState();

beforeEach(() => setFixedNow(new Date(2026, 9, 22, 7, 40)));
afterEach(() => setFixedNow(null));

describe('Sửa ngày: Xóa on an entry with a live break plan', () => {
  it('says the plan ended too, in the toast and the undo label, and Hoàn tác restores both', async () => {
    const user = userEvent.setup();
    setup(true);
    await user.click(screen.getByRole('button', { name: new RegExp(`^06:35, ${PHONE}`) }));
    await user.click(screen.getByRole('button', { name: copy.common.remove }));
    expect(state().data.entries.phone?.archivedAt).toBeDefined();
    expect(state().data.breakPlans.p1?.status).toBe('ended');
    expect(useUIStore.getState().toast?.text).toBe(copy.breakPlan.deleted(PHONE));
    expect(state().undo?.label).toBe(copy.breakPlan.deleted(PHONE));
    act(() => {
      revertUndo();
    });
    expect(state().data.entries.phone?.archivedAt).toBeUndefined();
    expect(state().data.breakPlans.p1?.status).toBe('active');
  });

  it('keeps the v1 text when the entry has no plan', async () => {
    const user = userEvent.setup();
    setup(false);
    await user.click(screen.getByRole('button', { name: new RegExp(`^06:35, ${PHONE}`) }));
    await user.click(screen.getByRole('button', { name: copy.common.remove }));
    expect(useUIStore.getState().toast?.text).toBe(copy.onboarding.list.deleted(PHONE));
  });
});
