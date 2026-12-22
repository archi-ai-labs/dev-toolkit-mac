// The two-slips check through the whole app: when it opens (never miss twice), and how a replacement
// habit started from it answers it.
import { fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { vi as copy } from '../../copy/vi';
import { avoided, byId, entry, plan, slip } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, BreakPlan, ScorecardEntry } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { at, day, hashPath, NOW, renderApp, resetStores, settle, store, TODAY, topDialog } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

beforeEach(() => setFixedNow(NOW));
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const b = copy.breakPlan;
const PHONE = 'Lướt điện thoại trên giường';

function badDay(plans: BreakPlan[], phone: Partial<ScorecardEntry> = {}): AppData {
  const base = day();
  const e = entry('phone', { label: PHONE, timeMin: 395, location: 'phòng ngủ', order: 1500, rating: '-', ...phone });
  return { ...base, entries: { ...base.entries, phone: e }, breakPlans: byId(...plans) };
}
const phonePlan = (over: Partial<BreakPlan> = {}): BreakPlan =>
  plan('p1', { entryId: 'phone', cue: { precedingEntryId: 'wake', feelings: ['tired'] }, need: 'rest', startDate: addDays(TODAY, -6), ...over });
const phoneRow = () =>
  screen.getByRole('button', { name: new RegExp(`^06:35, ${PHONE}`) }).closest<HTMLElement>('[data-entry-id]') as HTMLElement;
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('an avoidance logged between two slips', () => {
  it('on an unscheduled day: B1 shows no check, and Tiến độ the recovery, as the two cannot both be true', async () => {
    // TODAY is Thursday 2026-10-22. Weekdays: Fri 16 slip, Sat 17 avoided (unscheduled), Mon 19 slip.
    const p = phonePlan({ events: [slip('2026-10-16'), avoided('2026-10-17'), slip('2026-10-19')] });
    resetStores(badDay([p], { schedule: { kind: 'weekdays' } }));
    at('/break/p1', 1);
    renderApp();
    await settle();
    const check = within(topDialog()).queryByText(b.check.sub) !== null;
    fireEvent.click(within(topDialog()).getByRole('link', { name: b.sheet.pages['tien-do'] }));
    await settle();
    const recovery = within(topDialog()).queryByText(b.sheet.recoveries(1)) !== null;
    expect({ check, recovery }).toEqual({ check: false, recovery: true });
  });
});

describe('the replacement habit the check offers', () => {
  it('answers the check once the habit is created: the row no longer says the plan needs adjusting', async () => {
    resetStores(badDay([phonePlan({ events: [slip(addDays(TODAY, -1), 'vừa tắt báo thức'), slip(TODAY)] })]));
    at('/day');
    renderApp();
    await settle();
    fireEvent.click(within(phoneRow()).getByRole('button', { name: b.row.check }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.check.replacement }));
    await settle();
    expect(hashPath()).toBe('/new/behavior');
    click(copy.wizard.replacement.chips.rest[0] as string);
    click(copy.common.next);
    await settle();
    fireEvent.change(screen.getByRole('textbox', { name: copy.wizard.tiny.title }), { target: { value: 'Nhắm mắt, nghe 1 bài' } });
    click(copy.common.next);
    await settle();
    fireEvent.change(screen.getByRole('textbox', { name: 'Ở đâu' }), { target: { value: 'phòng ngủ' } });
    fireEvent.click(screen.getByRole('radio', { name: 'Có' }));
    click(copy.common.next);
    await settle();
    click(copy.wizard.review.start);
    await settle(60);
    expect(hashPath()).toBe('/day');
    expect(store().breakPlans.p1?.replacementHabitId).toBeDefined();
    expect(store().breakPlans.p1?.slipCheckAckOn).toBe(TODAY);
    expect(within(phoneRow()).queryByRole('button', { name: b.row.check })).toBeNull();
  });
});
