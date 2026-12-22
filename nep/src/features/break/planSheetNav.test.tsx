// B1 over Ngày and the entry sheet it links to, through the whole app on hash routing: where a delete
// lands, history between the two sheets, and where focus goes when B1 closes over a rebuilt row.
import { act, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { depthNow } from '../../app/routes';
import { vi as copy } from '../../copy/vi';
import { avoided, byId, entry, plan, slip } from '../../domain/__fixtures__/builders';
import { addDays } from '../../domain/time';
import type { AppData, BreakPlan } from '../../domain/types';
import { setFixedNow } from '../../platform/clock';
import { dismissToast } from '../../store/uiStore';
import { at, day, goBack, hashPath, NOW, renderApp, resetStores, settle, store, toast, TODAY, topDialog } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

beforeEach(() => setFixedNow(NOW));
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const b = copy.breakPlan;
const PHONE = 'Lướt điện thoại trên giường';

function badDay(plans: BreakPlan[], phone: Partial<AppData['entries'][string]> = {}): AppData {
  const base = day();
  const e = entry('phone', { label: PHONE, timeMin: 395, location: 'phòng ngủ', order: 1500, rating: '-', ...phone });
  return { ...base, entries: { ...base.entries, phone: e }, breakPlans: byId(...plans) };
}
const phonePlan = (over: Partial<BreakPlan> = {}): BreakPlan =>
  plan('p1', { entryId: 'phone', cue: { precedingEntryId: 'wake', feelings: [] }, startDate: addDays(TODAY, -6), ...over });
const endedPlan = (): BreakPlan => {
  const p = phonePlan({ status: 'ended', endedAt: `${addDays(TODAY, -1)}T05:00:00.000Z`, events: [avoided(addDays(TODAY, -2))] });
  delete (p as Partial<BreakPlan>).reviewOn;
  return p;
};

const phoneLabel = () => screen.getByRole('button', { name: new RegExp(`^06:35, ${PHONE}`) });
const openSheets = () => document.querySelectorAll('dialog[open]').length;
const inSheet = (name: string) => within(topDialog()).getByRole('button', { name });
/** The Chỉnh kế hoạch item of B1's main page, where Sửa việc này and Kết thúc kế hoạch are. */
const manageItem = () => within(topDialog()).getByRole('link', { name: b.sheet.pages.chinh });

async function openApp(data: AppData, path = '/day', depth = 0) {
  resetStores(data);
  at(path, depth);
  renderApp();
  await settle();
}

/** Focus first, as a real tap or keypress does, then click. */
async function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
  await settle();
}

async function back() {
  await goBack();
}

describe('Xóa việc này on the entry sheet that B1 opened (Sửa việc này)', () => {
  it('closes both sheets onto Ngày with the combined toast, and Hoàn tác restores the entry and the live plan', async () => {
    await openApp(badDay([phonePlan()]));
    await press(phoneLabel());
    await press(manageItem());
    await press(inSheet(b.sheet.editEntry));
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/entry/phone', depth: 3 });
    await press(inSheet(copy.today.entry.remove));

    expect(store().entries.phone?.archivedAt).toBeDefined();
    expect(store().breakPlans.p1?.status).toBe('ended');
    expect({ path: hashPath(), depth: depthNow(), sheets: openSheets() }).toEqual({ path: '/day', depth: 0, sheets: 0 });
    expect(toast()?.text).toBe(b.deleted(PHONE));
    // The pressed button went with the sheets: the toast's Hoàn tác has focus.
    const undo = screen.getByRole('button', { name: copy.common.undo });
    expect(undo).toHaveFocus();

    fireEvent.click(undo);
    await settle();
    expect(store().entries.phone?.archivedAt).toBeUndefined();
    expect(store().breakPlans.p1?.status).toBe('active');
    expect(screen.getByRole('button', { name: b.row.avoidName(PHONE) })).toBeInTheDocument();
  });

  it('lands back where B1 was opened from (Bản thân)', async () => {
    await openApp(badDay([phonePlan({ identityId: 'i1' })]), '/identities');
    fireEvent.click(screen.getByRole('link', { name: copy.identities.planRow(PHONE) }));
    await settle();
    expect(hashPath()).toBe('/break/p1');
    fireEvent.click(manageItem());
    await settle();
    fireEvent.click(inSheet(b.sheet.editEntry));
    await settle();
    fireEvent.click(inSheet(copy.today.entry.remove));
    await settle();
    expect({ path: hashPath(), sheets: openSheets() }).toEqual({ path: '/identities', sheets: 0 });
    expect(toast()?.text).toBe(b.deleted(PHONE));
  });

  it('with B1 opened by a link (nothing under it), lands on Ngày', async () => {
    await openApp(badDay([phonePlan()]), '/break/p1', 0);
    fireEvent.click(manageItem());
    await settle();
    fireEvent.click(inSheet(b.sheet.editEntry));
    await settle();
    fireEvent.click(inSheet(copy.today.entry.remove));
    await settle();
    expect({ path: hashPath(), depth: depthNow(), sheets: openSheets() }).toEqual({ path: '/day', depth: 0, sheets: 0 });
    expect(toast()?.text).toBe(b.deleted(PHONE));
  });

  it('reached from an ended plan (Kế hoạch trước → Đánh giá lại việc này), lands on Ngày', async () => {
    await openApp(badDay([endedPlan()]));
    fireEvent.click(phoneLabel());
    await settle();
    fireEvent.click(inSheet(b.previous(1)));
    await settle();
    fireEvent.click(inSheet(b.sheet.rerate));
    await settle();
    expect(hashPath()).toBe('/entry/phone');
    fireEvent.click(inSheet(copy.today.entry.remove));
    await settle();
    expect({ path: hashPath(), depth: depthNow(), sheets: openSheets() }).toEqual({ path: '/day', depth: 0, sheets: 0 });
  });
});

describe('B1 of a plan whose entry is deleted', () => {
  it('a link or a history entry to it is replaced with Ngày', async () => {
    await openApp(badDay([endedPlan()], { archivedAt: `${addDays(TODAY, -1)}T05:00:00.000Z` }), '/break/p1', 1);
    expect({ path: hashPath(), depth: depthNow(), sheets: openSheets() }).toEqual({ path: '/day', depth: 1, sheets: 0 });
  });
});

describe('B1 and the entry sheet do not stack in history', () => {
  it('Sửa việc này ↔ Xem kế hoạch bớt, twice: back on Chỉnh kế hoạch each time, then the main page and Ngày', async () => {
    await openApp(badDay([phonePlan()]));
    fireEvent.click(phoneLabel());
    await settle();
    fireEvent.click(manageItem());
    await settle();
    for (let i = 0; i < 2; i++) {
      fireEvent.click(inSheet(b.sheet.editEntry));
      await settle();
      expect(hashPath()).toBe('/entry/phone');
      fireEvent.click(inSheet(b.open));
      await settle();
      expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/break/p1/chinh', depth: 2 });
    }
    await back();
    expect(hashPath()).toBe('/break/p1');
    await back();
    expect({ path: hashPath(), sheets: openSheets() }).toEqual({ path: '/day', sheets: 0 });
  });

  it('entry sheet → B1 → Chỉnh kế hoạch → Sửa việc này: back to the same entry sheet', async () => {
    await openApp(badDay([phonePlan()]), '/entry/phone', 1);
    fireEvent.click(inSheet(b.open));
    await settle();
    fireEvent.click(manageItem());
    await settle();
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/break/p1/chinh', depth: 3 });
    fireEvent.click(inSheet(b.sheet.editEntry));
    await settle();
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/entry/phone', depth: 1 });
  });

  it('Kế hoạch trước ↔ Đánh giá lại việc này: back to the same entry sheet, and one close returns to Ngày', async () => {
    await openApp(badDay([endedPlan()]));
    fireEvent.click(phoneLabel());
    await settle();
    for (let i = 0; i < 2; i++) {
      fireEvent.click(inSheet(b.previous(1)));
      await settle();
      expect(hashPath()).toBe('/break/p1');
      fireEvent.click(inSheet(b.sheet.rerate));
      await settle();
      expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/entry/phone', depth: 1 });
    }
    await back();
    expect({ path: hashPath(), sheets: openSheets() }).toEqual({ path: '/day', sheets: 0 });
  });

  it('entry sheet → B1 → Nhìn lại → Kết thúc kế hoạch: Đánh giá lại việc này still goes back to the entry sheet', async () => {
    const due = phonePlan({ startDate: addDays(TODAY, -30), reviewOn: addDays(TODAY, -2), events: [avoided(addDays(TODAY, -3))] });
    await openApp(badDay([due]), '/entry/phone', 1);
    fireEvent.click(inSheet(b.open));
    await settle();
    fireEvent.click(inSheet(b.sheet.reviewOpen));
    await settle();
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/break/p1/reflect', depth: 3 });
    fireEvent.click(screen.getByRole('radio', { name: b.reflect.cueAnswers.gone }));
    fireEvent.click(screen.getByRole('button', { name: b.sheet.end }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.endConfirm }));
    await settle();
    expect(store().breakPlans.p1?.status).toBe('ended');
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/break/p1', depth: 2 });
    fireEvent.click(inSheet(b.sheet.rerate));
    await settle();
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/entry/phone', depth: 1 });
  });
});

describe('closing B1 after it rebuilt the row it was opened from', () => {
  it('after Kết thúc, focus returns to the plain row, also while the undo toast is up', async () => {
    await openApp(badDay([phonePlan({ events: [avoided(addDays(TODAY, -1))] })]));
    await press(phoneLabel());
    await press(manageItem());
    await press(inSheet(b.sheet.end));
    await press(inSheet(b.sheet.endConfirm));
    expect(store().breakPlans.p1?.status).toBe('ended');
    expect(toast()?.text).toBe(b.sheet.ended);
    // Ending from Chỉnh kế hoạch goes back to the main page, now the ended plan.
    expect({ path: hashPath(), depth: depthNow() }).toEqual({ path: '/break/p1', depth: 1 });
    await back();
    expect(hashPath()).toBe('/day');
    const row = phoneLabel();
    expect(row).toHaveAccessibleName(`06:35, ${PHONE}, đánh giá: đi ngược`);
    expect(row).toHaveFocus();
    act(() => dismissToast());
    await settle();
    expect(row).toHaveFocus();
  });

  it('after Để sau on the two-slips check, focus returns to the row’s AvoidControl', async () => {
    const twoSlips = phonePlan({ events: [avoided(addDays(TODAY, -3)), slip(addDays(TODAY, -2)), slip(addDays(TODAY, -1))] });
    await openApp(badDay([twoSlips]));
    await press(screen.getByRole('button', { name: b.row.check }));
    expect(hashPath()).toBe('/break/p1');
    await press(inSheet(b.check.later));
    expect(screen.queryByRole('button', { name: b.row.check })).toBeNull();
    await back();
    expect(hashPath()).toBe('/day');
    expect(screen.getByRole('button', { name: b.row.avoidName(PHONE) })).toHaveFocus();
  });
});
