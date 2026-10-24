// Flows that cross screens and areas, through the whole app under StrictMode on hash routing (the
// history stack, the shared TodayScreen behind its sheets, the wizard over Ngày). Each screen's own
// behaviour is tested in its area.
import { act, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// Browser-only effects (share sheet, service worker, persist prompt) are observed, not performed.
vi.mock('../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../platform/device')>();
  return {
    ...real,
    shareText: vi.fn(async () => 'copied' as const),
    registerServiceWorker: vi.fn(),
    checkForAppUpdate: vi.fn(),
    requestPersist: vi.fn(async () => true),
  };
});

import { vi as copy } from '../copy/vi';
import { avoided, byId, done, entry, habit, keyed, missed, plan, planTask, slip } from '../domain/__fixtures__/builders';
import { BASELINE_RUN_ID } from '../domain/migrations';
import { makeDemoData } from '../domain/seed';
import { addDays } from '../domain/time';
import { SCHEMA_VERSION, type AppData, type BreakPlan, type Habit, type HabitDraft } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import * as device from '../platform/device';
import { newId } from '../platform/ids';
import { memoryKV } from '../platform/kv';
import { useAppStore } from '../store/appStore';
import { useDraftStore } from '../store/draftStore';
import { initPersistence, stopPersistence } from '../store/persistence';
import { useUIStore } from '../store/uiStore';
import { at, day, goBack, hashPath, NOW, renderApp, resetStores, settle, store, toast, TODAY, topDialog } from '../test/appHarness';

const w = copy.wizard;

// Whole-app flows wait for real timers (history pops, the 3 s vote line, the insertion moment); on a
// busy machine some outlast the 5 s default.
vi.setConfig({ testTimeout: 20_000 });

beforeEach(() => setFixedNow(NOW));
afterEach(() => {
  setFixedNow(null);
  vi.restoreAllMocks();
});

const click = (name: string | RegExp) => fireEvent.click(screen.getByRole('button', { name }));
const draft = () => useDraftStore.getState().draft;
const checkOf = (action: string) => screen.getByRole('button', { name: copy.today.checkLabel(action) });
/** Opens a page of the open habit sheet from its item on the main page. */
async function openHabitPage(page: keyof typeof copy.habit.sheet.pages) {
  fireEvent.click(within(topDialog()).getByRole('link', { name: copy.habit.sheet.pages[page] }));
  await settle();
}

/** An item of the open plan sheet's main page, named by its page. */
const planItem = (page: keyof typeof copy.breakPlan.sheet.pages) =>
  within(topDialog()).getByRole('link', { name: copy.breakPlan.sheet.pages[page] });
/** Opens a page of the open plan sheet from its item on the main page. */
async function openPlanPage(page: keyof typeof copy.breakPlan.sheet.pages) {
  fireEvent.click(planItem(page));
  await settle();
}

/** Complete except for the commit; anchored on Ăn sáng. */
const completeDraft: HabitDraft = {
  mode: 'create',
  anchor: { type: 'entry', id: 'e2' },
  identity: { existingId: 'i1' },
  behavior: 'Viết nhật ký 10 phút',
  schedule: { kind: 'daily' },
  twoMinute: 'Viết 1 dòng',
  location: 'bàn ăn',
  laws: {},
  dismissed: [],
  startedAt: '2026-10-22T00:00:00.000Z',
};
/** Only the behavior is written. */
const halfDraft: HabitDraft = { ...completeDraft, twoMinute: undefined, anchor: undefined, location: undefined };

/** h1 done every day from 10-01, then confirmed misses on the last two scheduled days: missedTwice. */
function missedTwiceDay() {
  const doneDays = Array.from({ length: 19 }, (_, i) => done('h1', addDays('2026-10-01', i)));
  return day({ data: { checkIns: keyed(...doneDays, missed('h1', addDays(TODAY, -2)), missed('h1', addDays(TODAY, -1))) } });
}

async function openApp(path = '/', depth = 0) {
  at(path, depth);
  renderApp();
  await settle();
}

async function walkToTiny() {
  fireEvent.click(screen.getByRole('button', { name: /^07:15, Ăn sáng/ }));
  await settle();
  click(copy.today.entry.addHabit);
  await settle();
  expect(hashPath()).toBe('/new/behavior');
  fireEvent.change(screen.getByPlaceholderText(w.behavior.placeholder), { target: { value: 'Viết nhật ký 10 phút' } });
  click(copy.common.next);
  await settle();
  expect(hashPath()).toBe('/new/tiny');
}

describe('sheets and screens return along the path they came', () => {
  it('Bản thân -> habit sheet -> Chỉnh thói quen -> edit -> Lưu -> back lands on Bản thân again', async () => {
    resetStores(day());
    await openApp('/identities/i1');
    fireEvent.click(screen.getByRole('link', { name: /mở sách, đọc 1 trang/i }));
    await settle();
    expect(hashPath()).toBe('/habit/h1');
    await openHabitPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.edit }));
    await settle();
    expect(hashPath()).toBe('/habit/h1/edit');
    fireEvent.change(screen.getByRole('textbox', { name: copy.habit.edit.location }), { target: { value: 'ban công' } });
    click(copy.common.save);
    await settle();
    expect(store().habits.h1?.location).toBe('ban công');
    expect(hashPath()).toBe('/habit/h1/chinh');
    await goBack();
    expect(hashPath()).toBe('/habit/h1');
    await goBack();
    expect(hashPath()).toBe('/identities/i1');
  });

  it('deleting an entry with a habit on it moves the habit, closes the sheet, and Hoàn tác restores both', async () => {
    resetStores(day());
    await openApp();
    fireEvent.click(screen.getByRole('button', { name: /^07:00, Pha cà phê/ }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.remove }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.reanchor.confirm }));
    await settle();
    expect(store().entries.e1?.archivedAt).toBeDefined();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'wake' });
    expect(hashPath()).toBe('/');
    click(copy.common.undo);
    expect(store().entries.e1?.archivedAt).toBeUndefined();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e1' });
  });
});

describe('Ngày on open', () => {
  it('scrolls to the next pending habit after now, and the jump pill focuses its check', async () => {
    const calls: Element[] = [];
    Element.prototype.scrollIntoView = vi.fn(function (this: Element) {
      calls.push(this);
    });
    resetStores(
      day({
        habits: [
          habit('h1', { anchor: { type: 'entry', id: 'e1' } }),
          habit('h2', {
            anchor: { type: 'entry', id: 'e3' },
            levels: [{ from: '2026-10-01', text: 'Nghe 1 bài podcast', reason: 'start' }],
          }),
        ],
      }),
    );
    try {
      await openApp();
      expect(calls.map((el) => (el as HTMLElement).dataset.habitId)).toContain('h2');
      fireEvent.click(screen.getByRole('button', { name: /^Tiếp theo: Nghe 1 bài podcast/u }));
      expect(checkOf('Nghe 1 bài podcast')).toHaveFocus();
    } finally {
      delete (Element.prototype as { scrollIntoView?: unknown }).scrollIntoView;
    }
  });
});

describe('check-off', () => {
  it('on a habit that starts tomorrow, shows as done, and a re-tap undoes it (Flow C 3-4)', async () => {
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, startDate: addDays(TODAY, 1) })] }));
    await openApp();
    const action = 'Mở sách, đọc 1 trang';
    fireEvent.click(checkOf(action));
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]?.status).toBe('done');
    expect(checkOf(action)).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByText(copy.today.tallyCount(1))).toBeInTheDocument();
    expect(screen.getAllByText('+1 lần là người đọc sách').some((el) => !el.className.includes('inactive'))).toBe(true);

    // The sheet offers the unmark too.
    fireEvent.click(screen.getByRole('button', { name: `Sau khi pha cà phê: ${action}` }));
    await settle();
    expect(within(topDialog()).getByRole('button', { name: copy.habit.today.unmark })).toBeInTheDocument();
    await goBack();

    fireEvent.click(checkOf(action));
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
  });

  it('on a day off the schedule, also logs a bonus that a re-tap undoes', async () => {
    resetStores(
      day({
        habits: [
          habit('h1', {
            anchor: { type: 'entry', id: 'e1' },
            schedules: [{ from: '2026-10-01', value: { kind: 'weekends' } }],
          }),
        ],
      }),
    );
    await openApp();
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle();
    expect(checkOf('Mở sách, đọc 1 trang')).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle();
    expect(store().checkIns[`h1|${TODAY}`]).toBeUndefined();
  });

  it('a backfill answer after it takes "Hoàn tác" off the check-off toast (the snapshot is gone)', async () => {
    const doneDays = Array.from({ length: 19 }, (_, i) => done('h1', addDays('2026-10-01', i)));
    resetStores(day({ data: { checkIns: keyed(...doneDays) } }));
    await openApp();
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle();
    expect(toast()?.actions?.map((a) => a.label)).toContain(copy.common.undo);

    fireEvent.click(screen.getAllByRole('button', { name: copy.today.backfillDone })[0] as HTMLElement);
    await settle();
    expect(useAppStore.getState().undo).toBeNull();
    expect(screen.queryByRole('button', { name: copy.common.undo })).toBeNull();
    expect(store().checkIns[`h1|${TODAY}`]?.status).toBe('done');
  });

  it('the amber block leaves the row once the check-off repairs the rhythm', async () => {
    resetStores(missedTwiceDay());
    await openApp();
    expect(screen.getByText(copy.habit.missedTwice.text)).toBeInTheDocument();
    fireEvent.click(checkOf('Mở sách, đọc 1 trang'));
    await settle(3100);
    expect(store().checkIns[`h1|${TODAY}`]?.status).toBe('done');
    expect(screen.queryByText(copy.habit.missedTwice.text)).toBeNull();
  });
});

describe('the wizard over Ngày', () => {
  it('Flow B from the entry sheet commits once, then plays and clears the insertion', async () => {
    resetStores(day());
    await openApp();
    await walkToTiny();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Viết 1 dòng' } });
    click(copy.common.next);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    click(copy.common.next);
    await settle();
    expect(hashPath()).toBe('/new/review');
    click(w.review.start);
    await settle();
    expect(hashPath()).toBe('/');
    expect(Object.keys(store().habits)).toHaveLength(2);
    expect(draft()).toBeNull();
    await settle(900);
    expect(useUIStore.getState().insertion).toBeNull();
  });

  it('after Đóng, back does not reopen the wizard', async () => {
    resetStores(day());
    await openApp();
    await walkToTiny();
    click(copy.common.close);
    await settle();
    expect(hashPath()).toBe('/');
    expect(toast()?.text).toBe(w.closed);
    await goBack();
    expect(hashPath()).not.toMatch(/^\/new\//);
  });

  it('after Bắt đầu, back finds no wizard step and no entry sheet left behind', async () => {
    resetStores(day());
    await openApp();
    await walkToTiny();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Viết 1 dòng' } });
    click(copy.common.next);
    await settle();
    click(copy.common.next);
    await settle();
    click(w.review.start);
    await settle(900);
    expect(hashPath()).toBe('/');
    const seen: string[] = [];
    for (let i = 0; i < 4; i++) {
      await goBack();
      seen.push(hashPath());
    }
    expect(seen).toEqual(['/', '/', '/', '/']);
  });

  it('Bắt đầu with a prep attached to an entry deleted since creates the habit, the prep as a task', async () => {
    const data = day();
    data.entries.e2 = { ...data.entries.e2!, archivedAt: '2026-10-22T00:10:00.000Z' };
    resetStores(data, {
      ...completeDraft,
      anchor: { type: 'entry', id: 'e3' },
      location: 'xe',
      laws: { easy: { prep: 'Để sổ trong túi', attachToEntryId: 'e2' } },
    });
    const thrown: unknown[] = [];
    const onError = (e: ErrorEvent) => {
      thrown.push(e.error);
      e.preventDefault();
    };
    window.addEventListener('error', onError);
    try {
      await openApp();
      click(copy.today.draftContinue);
      await settle();
      expect(hashPath()).toBe('/new/review');
      click(w.review.start);
      await settle();
    } finally {
      window.removeEventListener('error', onError);
    }
    expect(thrown).toEqual([]);
    const created = Object.values(store().habits).find((h) => h.id !== 'h1');
    expect(created?.laws.easy?.attachToEntryId).toBeUndefined();
    expect(created?.tasks.some((t) => t.text === 'Để sổ trong túi')).toBe(true);
  });

  it('Làm tiếp on a complete draft: "Quay lại sửa" and the header "Quay lại" go one step back', async () => {
    resetStores(day(), completeDraft);
    await openApp();
    click(copy.today.draftContinue);
    await settle();
    expect(hashPath()).toBe('/new/review');
    click(w.review.backToEdit);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/new/tiny');
    expect(draft()).not.toBeNull();
  });

  it('a draft the user wrote into is not replaced without asking from the foot of Ngày', async () => {
    resetStores(day(), halfDraft);
    await openApp();
    expect(screen.getByText(copy.today.draftResume('Viết nhật ký 10 phút'))).toBeInTheDocument();
    click(copy.today.addHabit);
    await settle();
    expect(within(topDialog()).getByRole('button', { name: w.pendingDraft.resume })).toBeInTheDocument();
    fireEvent.click(within(topDialog()).getByRole('button', { name: w.pendingDraft.resume }));
    await settle();
    expect(hashPath()).toMatch(/^\/new\//);
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });

  it('nor from "Thêm thói quen sau việc này" on an entry sheet', async () => {
    resetStores(day(), halfDraft);
    await openApp('/entry/e2', 1);
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.addHabit }));
    await settle();
    expect(within(topDialog()).getByRole('button', { name: w.pendingDraft.startOver })).toBeInTheDocument();
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });
});

describe('re-anchoring ("Gắn sau việc khác")', () => {
  it('from the amber block on the timeline: Quay lại lands on the habit sheet, then back closes it', async () => {
    resetStores(missedTwiceDay());
    await openApp();
    fireEvent.click(screen.getAllByRole('button', { name: copy.habit.missedTwice.reanchor })[0] as HTMLElement);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    expect(draft()?.mode).toBe('reanchor');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/habit/h1');
    expect(draft()).toBeNull();
    expect(document.querySelector('dialog[open]')).not.toBeNull();
    await goBack();
    expect(hashPath()).toBe('/');
  });

  it('from Chỉnh thói quen: picking Ăn sáng and Tiếp re-anchors and returns to that page', async () => {
    resetStores(day());
    await openApp();
    fireEvent.click(screen.getByRole('button', { name: 'Sau khi pha cà phê: Mở sách, đọc 1 trang' }));
    await settle();
    await openHabitPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    fireEvent.click(screen.getByRole('radio', { name: /Ăn sáng/ }));
    click(copy.common.next);
    await settle();
    expect(store().habits.h1?.anchor).toEqual({ type: 'entry', id: 'e2' });
    expect(hashPath()).toBe('/habit/h1/chinh');
    expect(draft()).toBeNull();
  });

  it('re-picking its own anchor keeps a habit\'s own time', async () => {
    resetStores(day({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' }, timeMin: 425 })] }));
    await openApp('/habit/h1', 1);
    await openHabitPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    click(copy.common.next);
    await settle();
    expect(store().habits.h1?.timeMin).toBe(425);
  });

  it('gives a saved "Bạn đang thêm dở" draft back when it ends with Quay lại', async () => {
    resetStores(day(), halfDraft);
    await openApp();
    fireEvent.click(screen.getByRole('button', { name: 'Sau khi pha cà phê: Mở sách, đọc 1 trang' }));
    await settle();
    await openHabitPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/habit/h1/chinh');
    await goBack();
    await goBack();
    expect(hashPath()).toBe('/');
    expect(draft()).toEqual(halfDraft);
    expect(screen.getByText(copy.today.draftResume('Viết nhật ký 10 phút'))).toBeInTheDocument();
  });

  it('and when it ends with Đóng', async () => {
    resetStores(day(), halfDraft);
    await openApp('/habit/h1', 1);
    await openHabitPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.actions.reanchor }));
    await settle();
    click(copy.common.close);
    await settle(60);
    expect(draft()?.behavior).toBe('Viết nhật ký 10 phút');
  });

  it('a re-anchor draft left from a closed session is not shown as a habit being added', async () => {
    resetStores(day(), {
      ...completeDraft,
      mode: 'reanchor',
      reanchorHabitId: 'h1',
      anchor: { type: 'entry', id: 'e1' },
      behavior: 'Đọc sách 20 phút',
      twoMinute: 'Mở sách, đọc 1 trang',
    });
    await openApp();
    expect(screen.queryByText(copy.today.draftResume('Mở sách, đọc 1 trang'))).toBeNull();
  });
});

describe('a prep line whose entry is deleted', () => {
  it('moves with the delete, and every lever of the habit still saves', async () => {
    resetStores(
      day({
        habits: [
          habit('h1', {
            anchor: { type: 'entry', id: 'e3' },
            laws: { easy: { prep: 'Để chìa khóa xe cạnh cửa', attachToEntryId: 'e2' } },
          }),
        ],
      }),
    );
    await openApp();
    // "Ăn sáng" carries only the prep, so it is deleted without the re-anchor dialog.
    fireEvent.click(screen.getByRole('button', { name: /^07:15, Ăn sáng/ }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.remove }));
    await settle();
    expect(store().entries.e2?.archivedAt).toBeDefined();
    // It now hangs off the entry before the deleted one.
    expect(store().habits.h1?.laws.easy?.attachToEntryId).toBe('e1');

    fireEvent.click(screen.getByRole('button', { name: 'Sau khi chạy xe đi làm: Mở sách, đọc 1 trang' }));
    await settle();
    await openHabitPage('meo');
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.habit.levers.addFor('thỏa mãn') }));
    await settle();
    fireEvent.change(within(topDialog()).getByRole('textbox', { name: copy.habit.levers.satisfyingField }), {
      target: { value: 'Gạch chân câu thích nhất' },
    });
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.common.save }));
    await settle();
    expect(store().habits.h1?.laws.satisfying?.reward).toBe('Gạch chân câu thích nhất');
  });
});

// ---------------------------------------------------------------------------------------------
// v1.1 "Bớt một thói quen" (SPEC §13): the whole path through the app, the way §13.8's checklist
// walks it. Each break screen's own behaviour is tested in src/features/break.

const b = copy.breakPlan;
const PHONE = 'Lướt điện thoại trên giường';

/** day() plus the '−' entry "Lướt điện thoại trên giường" at 06:35, right after waking up. */
function badDay(over: { habits?: Habit[]; plans?: BreakPlan[]; data?: Partial<AppData> } = {}): AppData {
  const base = day(over.habits ? { habits: over.habits } : {});
  const phone = entry('phone', { label: PHONE, timeMin: 395, location: 'phòng ngủ', order: 1500, rating: '-' });
  return { ...base, entries: { ...base.entries, phone }, breakPlans: byId(...(over.plans ?? [])), ...over.data };
}

/** A live plan on the phone entry, cued by waking up, started a week ago. */
const phonePlan = (over: Partial<BreakPlan> = {}): BreakPlan =>
  plan('p1', { entryId: 'phone', cue: { precedingEntryId: 'wake', feelings: ['tired'] }, need: 'rest', startDate: addDays(TODAY, -6), ...over });

const phoneLabel = () => screen.getByRole('button', { name: new RegExp(`^06:35, ${PHONE}`) });
const rowOf = (el: HTMLElement): HTMLElement => {
  const row = el.closest<HTMLElement>('[data-entry-id]');
  if (!row) throw new Error('no row');
  return row;
};
const plansNow = () => Object.values(store().breakPlans);

describe('Bớt một thói quen, end to end (SPEC §13.8)', () => {
  it('entry sheet → 6-step wizard → Ngày with focus on the control → one avoidance → the plan sheet → a neutral slip', async () => {
    resetStores(badDay());
    await openApp();
    // No '−' row carries a start control before a plan exists.
    expect(screen.queryByRole('button', { name: b.row.avoidName(PHONE) })).toBeNull();

    // '+' entry: v1 sheet, no start.
    fireEvent.click(screen.getByRole('button', { name: /^07:15, Ăn sáng/ }));
    await settle();
    expect(within(topDialog()).queryByRole('button', { name: b.start })).toBeNull();
    expect(within(topDialog()).getByRole('button', { name: copy.today.entry.addHabit })).toBeInTheDocument();
    await goBack();

    // The '−' entry: the secondary start with its helper, and no "+ Thêm thói quen sau việc này".
    fireEvent.click(phoneLabel());
    await settle();
    const start = within(topDialog()).getByRole('button', { name: b.start });
    expect(start).toHaveAccessibleDescription(b.startHint);
    expect(within(topDialog()).queryByRole('button', { name: copy.today.entry.addHabit })).toBeNull();

    fireEvent.click(start);
    await settle();
    expect(hashPath()).toBe('/break/new/phone/cue');
    expect(screen.getByRole('progressbar', { name: b.progress(1, 3) })).toBeInTheDocument();
    expect(screen.getByText(/^Ngay trước: Thức dậy/)).toBeInTheDocument();
    click(b.next);
    await settle();
    expect(hashPath()).toBe('/break/new/phone/levers');
    fireEvent.click(screen.getByRole('checkbox', { name: b.suggest.hide.phone[0] }));
    click(b.next);
    await settle();
    expect(hashPath()).toBe('/break/new/phone/review');
    // A double tap commits once.
    const commit = screen.getByRole('button', { name: b.review.start });
    fireEvent.click(commit);
    fireEvent.click(commit);
    await settle(60);

    expect(hashPath()).toBe('/');
    expect(plansNow()).toHaveLength(1);
    const created = plansNow()[0] as BreakPlan;
    expect(created).toMatchObject({ entryId: 'phone', status: 'active', cue: { precedingEntryId: 'wake' } });
    expect(created.invisible.map((t) => t.text)).toEqual([b.suggest.hide.phone[0]]);
    expect(created.identityId).toBeUndefined();
    expect(toast()?.text).toBe(b.review.started(PHONE));
    const control = screen.getByRole('button', { name: b.row.avoidName(PHONE) });
    expect(control).toHaveFocus();
    expect(control).toHaveAccessibleDescription(b.row.avoidHint);
    expect(control).not.toHaveAttribute('aria-pressed');
    expect(phoneLabel()).toHaveAccessibleName(`06:35, ${PHONE}, đánh giá: đi ngược, ${b.row.entryActive}`);
    expect(within(rowOf(control)).getByText(b.row.status(0))).toBeInTheDocument();
    // Line Q offers the one-time task.
    expect(within(rowOf(control)).getByRole('checkbox', { name: b.row.taskLine('chuyển cục sạc ra khỏi phòng ngủ') })).not.toBeChecked();

    // One tap: the count and the toast with Hoàn tác; the button itself does not change.
    const before = control.querySelector('svg')?.outerHTML;
    fireEvent.click(control);
    await settle();
    expect(store().breakPlans[created.id]?.events).toMatchObject([{ type: 'avoided', date: TODAY }]);
    expect(toast()?.text).toBe(b.row.logged(1));
    expect(toast()?.actions?.map((a) => a.label)).toEqual([copy.common.undo]);
    expect(within(rowOf(control)).getByText(b.row.status(1))).toBeInTheDocument();
    expect(control).toHaveAccessibleDescription(b.row.avoidHintSome(1));
    expect(control.querySelector('svg')?.outerHTML).toBe(before);
    expect(control).toHaveTextContent(b.row.avoid);
    click(copy.common.undo);
    expect(store().breakPlans[created.id]?.events).toEqual([]);
    fireEvent.click(screen.getByRole('button', { name: b.row.avoidName(PHONE) }));
    await settle();

    // The label opens the plan sheet over Ngày.
    fireEvent.click(phoneLabel());
    await settle();
    expect(hashPath()).toBe(`/break/${created.id}`);
    const sheet = topDialog();
    expect(within(sheet).getByRole('heading', { name: b.sheet.title(PHONE) })).toBeInTheDocument();
    expect(planItem('tien-do')).toHaveAccessibleDescription(b.sheet.status.avoided(1));

    // A slip: logged first, then one optional question, focus on the title; the pile stays.
    fireEvent.click(within(sheet).getByRole('button', { name: b.sheet.slip }));
    await settle();
    expect(store().breakPlans[created.id]?.events.map((e) => e.type)).toEqual(['avoided', 'slip']);
    const dialog = topDialog();
    expect(within(dialog).getByRole('heading', { name: b.slipDialog.title })).toHaveFocus();
    fireEvent.click(within(dialog).getByRole('button', { name: b.cue.feelings.tired }));
    expect(within(dialog).getByRole('textbox')).toHaveValue('mệt');
    fireEvent.click(within(dialog).getByRole('button', { name: b.slipDialog.save }));
    await settle();
    expect(store().breakPlans[created.id]?.events.at(-1)).toMatchObject({ type: 'slip', cueNote: 'mệt' });
    expect(planItem('tien-do')).toHaveAccessibleDescription(b.sheet.status.avoided(1));
    expect(within(topDialog()).getByText(b.sheet.slipLogged)).toBeInTheDocument();
    // One slip is not a check.
    expect(within(topDialog()).queryByText(b.check.title)).toBeNull();

    await goBack();
    expect(hashPath()).toBe('/');
  });

  it('a second slip on the next scheduled day opens the check on the sheet and the row; Để sau puts it away', async () => {
    resetStores(badDay({ plans: [phonePlan({ events: [avoided(addDays(TODAY, -3)), slip(addDays(TODAY, -1), 'vừa tắt báo thức')] })] }));
    await openApp();
    expect(within(rowOf(phoneLabel())).queryByRole('button', { name: b.row.check })).toBeNull();
    fireEvent.click(phoneLabel());
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.slip }));
    await settle();
    fireEvent.change(within(topDialog()).getByRole('textbox'), { target: { value: 'còn nằm trên giường' } });
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.slipDialog.save }));
    await settle();

    const sheet = topDialog();
    expect(within(sheet).getByText(b.check.title)).toBeInTheDocument();
    expect(within(sheet).getByText(b.check.sub)).toBeInTheDocument();
    expect(within(sheet).getByText(b.check.pending)).toBeInTheDocument();
    expect(within(sheet).getByText(b.slipNotes('vừa tắt báo thức; còn nằm trên giường'))).toBeInTheDocument();
    for (const name of Object.values(b.leverNames)) expect(within(sheet).getAllByRole('button', { name }).length).toBeGreaterThan(0);
    expect(within(sheet).getByRole('button', { name: b.check.replacement })).toBeInTheDocument();

    await goBack();
    // On the row: one line, Mực and Chì, that opens the sheet.
    fireEvent.click(within(rowOf(phoneLabel())).getByRole('button', { name: b.row.check }));
    await settle();
    expect(hashPath()).toBe('/break/p1');
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.check.later }));
    await settle();
    expect(store().breakPlans.p1?.slipCheckAckOn).toBe(TODAY);
    expect(within(topDialog()).queryByText(b.check.title)).toBeNull();
    await goBack();
    expect(within(rowOf(phoneLabel())).queryByRole('button', { name: b.row.check })).toBeNull();
  });

  it('the review: the row line opens Nhìn lại, Giữ nguyên kế hoạch saves and the line goes', async () => {
    const tasksDone = [planTask('t1', 'Chuyển cục sạc ra khỏi phòng ngủ', { doneAt: '2026-10-16T12:00:00.000Z' })];
    const events = [avoided(addDays(TODAY, -6)), avoided(addDays(TODAY, -3)), avoided(addDays(TODAY, -2), 1)];
    resetStores(badDay({ plans: [phonePlan({ startDate: addDays(TODAY, -9), reviewOn: addDays(TODAY, -2), invisible: tasksDone, events })] }));
    await openApp();
    fireEvent.click(within(rowOf(phoneLabel())).getByRole('button', { name: b.row.review }));
    await settle();
    expect(hashPath()).toBe('/break/p1/reflect');
    expect(screen.getByRole('heading', { level: 1, name: b.reflect.titleFirst })).toBeInTheDocument();
    expect(screen.getByText(b.reflect.sinceStart(3))).toBeInTheDocument();
    expect(screen.getByRole('checkbox', { name: 'Chuyển cục sạc ra khỏi phòng ngủ' })).toBeChecked();
    // Only the lever this plan uses, plus Chưa rõ.
    const helped = screen.getByRole('group', { name: b.reflect.helpedAsk });
    expect(within(helped).getAllByRole('radio').map((r) => r.closest('label')?.textContent)).toEqual([b.leverNames.hide, b.reflect.unsure]);
    fireEvent.click(within(helped).getByRole('radio', { name: b.leverNames.hide }));
    click(b.reflect.keep);
    await settle();

    expect(hashPath()).toBe('/');
    expect(toast()?.text).toBe(b.reflect.saved);
    expect(store().breakPlans.p1?.reviews).toEqual([{ on: TODAY, at: NOW.toISOString(), helped: 'hide' }]);
    expect(store().breakPlans.p1?.reviewOn).toBe(addDays(TODAY, 28));
    expect(within(rowOf(phoneLabel())).queryByRole('button', { name: b.row.review })).toBeNull();
  });

  it('the contract: card, share sheet, and Sửa and Tạo thẻ cam kết go back and forth without stacking', async () => {
    resetStores(badDay({ plans: [phonePlan({ unsatisfying: { partner: 'Lan', consequence: 'rửa bát cả tuần' } })] }));
    vi.mocked(device.shareText).mockClear();
    await openApp();
    fireEvent.click(phoneLabel());
    await settle();
    await openPlanPage('cach-bot');
    const sheet = topDialog();
    expect(within(sheet).getByText(b.sheet.contractRow('Lan', 'rửa bát cả tuần'))).toBeInTheDocument();
    fireEvent.click(within(sheet).getByRole('button', { name: b.sheet.contractMake }));
    await settle();
    expect(hashPath()).toBe('/break/p1/contract');
    const depth = (window.history.state as { nepDepth: number }).nepDepth;
    expect(screen.getByText(b.contract.partner('Lan'))).toBeInTheDocument();

    click(b.contract.share);
    await settle();
    expect(device.shareText).toHaveBeenCalledTimes(1);
    const [title, text] = vi.mocked(device.shareText).mock.calls[0] ?? [];
    expect(title).toBe(b.contract.title);
    expect(text).toContain(b.contract.consequence('rửa bát cả tuần'));
    expect(toast()?.text).toBe(b.contract.copied);

    click(b.contract.edit);
    await settle();
    expect(hashPath()).toBe('/break/p1/edit/contract');
    click(b.sheet.contractMake);
    await settle();
    expect(hashPath()).toBe('/break/p1/contract');
    expect((window.history.state as { nepDepth: number }).nepDepth).toBe(depth);
    click(b.contract.edit);
    await settle();
    click(copy.breakPlan.edit.done);
    await settle();
    expect(hashPath()).toBe('/break/p1/contract');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/break/p1/cach-bot');
  });

  it('the replacement: the habit wizard anchors after the cue entry, plays the insertion, and the sheet lists the habit', async () => {
    resetStores(badDay({ plans: [phonePlan()] }));
    await openApp();
    fireEvent.click(phoneLabel());
    await settle();
    await openPlanPage('thay-the');
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.replacementAdd }));
    await settle();
    expect(hashPath()).toBe('/new/behavior');
    expect(screen.getByText(copy.wizard.replacement.lead(PHONE, 'nghỉ cho đỡ mệt'))).toBeInTheDocument();
    const chip = copy.wizard.replacement.chips.rest[0] as string;
    click(chip);
    click(copy.common.next);
    await settle();
    fireEvent.change(screen.getByRole('textbox', { name: w.tiny.title }), { target: { value: 'Nhắm mắt, nghe 1 bài' } });
    click(copy.common.next);
    await settle();
    expect(hashPath()).toBe('/new/anchor');
    expect(screen.getByText(/^Gắn sau: Thức dậy/)).toBeInTheDocument();
    // v1's anchor step: "Thức dậy" has no place to copy, and an anchor at the start of the day asks for time.
    fireEvent.change(screen.getByRole('textbox', { name: 'Ở đâu' }), { target: { value: 'phòng ngủ' } });
    fireEvent.click(screen.getByRole('radio', { name: 'Có' }));
    click(copy.common.next);
    await settle();
    expect(hashPath()).toBe('/new/review');
    expect(screen.getByText(copy.wizard.replacement.reviewLine(PHONE))).toBeInTheDocument();
    click(w.review.start);
    await settle();

    expect(hashPath()).toBe('/');
    const habitId = store().breakPlans.p1?.replacementHabitId;
    expect(habitId).toBeDefined();
    expect(store().habits[habitId as string]?.anchor).toEqual({ type: 'entry', id: 'wake' });
    expect(useUIStore.getState().insertion?.habitId).toBe(habitId);

    fireEvent.click(phoneLabel());
    await settle();
    expect(planItem('thay-the')).toHaveAccessibleDescription('Nhắm mắt, nghe 1 bài');
    await openPlanPage('thay-the');
    const section = within(topDialog()).getByRole('region', { name: b.sheet.replacementHeading });
    expect(within(section).getByRole('button', { name: new RegExp(b.sheet.replacementVotes(0)) })).toBeInTheDocument();
    expect(within(topDialog()).queryByRole('button', { name: b.sheet.replacementAdd })).toBeNull();
  });

  it('ending: the row turns plain, the ended sheet moves a dependent habit up, and the entry sheet links the old plan', async () => {
    const h2 = habit('h2', { anchor: { type: 'entry', id: 'phone' }, levels: [{ from: '2026-10-01', text: 'Uống một cốc nước', reason: 'start' }] });
    resetStores(badDay({ habits: [habit('h1', { anchor: { type: 'entry', id: 'e1' } }), h2], plans: [phonePlan({ events: [avoided(addDays(TODAY, -1))] })] }));
    await openApp();
    fireEvent.click(phoneLabel());
    await settle();
    await openPlanPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.end }));
    await settle();
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.endConfirm }));
    await settle();
    expect(store().breakPlans.p1?.status).toBe('ended');
    expect(toast()?.text).toBe(b.sheet.ended);
    expect(toast()?.actions?.map((a) => a.label)).toEqual([copy.common.undo]);
    const sheet = topDialog();
    expect(within(sheet).getByRole('heading', { name: b.sheet.endedTitle(PHONE) })).toBeInTheDocument();
    expect(within(sheet).getByText(b.sheet.dependentsOne('Uống một cốc nước', 'Thức dậy'))).toBeInTheDocument();
    fireEvent.click(within(sheet).getByRole('button', { name: b.sheet.dependentsMove }));
    await settle();
    expect(store().habits.h2?.anchor).toEqual({ type: 'entry', id: 'wake' });
    expect(toast()?.text).toBe(b.sheet.dependentsMoved(1, 'Thức dậy'));

    await goBack();
    expect(hashPath()).toBe('/');
    expect(phoneLabel()).toHaveAccessibleName(`06:35, ${PHONE}, đánh giá: đi ngược`);
    expect(screen.queryByRole('button', { name: b.row.avoidName(PHONE) })).toBeNull();
    // The label opens the entry sheet again, which links the plan as history.
    fireEvent.click(phoneLabel());
    await settle();
    expect(hashPath()).toBe('/entry/phone');
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.previous(1) }));
    await settle();
    expect(hashPath()).toBe('/break/p1');
  });

  it('deleting an entry with a plan: no confirm, the combined toast, and Hoàn tác restores the entry and the plan', async () => {
    resetStores(badDay({ plans: [phonePlan()] }));
    await openApp();
    fireEvent.click(phoneLabel());
    await settle();
    await openPlanPage('chinh');
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.editEntry }));
    await settle();
    expect(hashPath()).toBe('/entry/phone');
    expect(within(topDialog()).getByText(b.live(0))).toBeInTheDocument();
    fireEvent.click(within(topDialog()).getByRole('button', { name: copy.today.entry.remove }));
    await settle();
    expect(store().entries.phone?.archivedAt).toBeDefined();
    expect(store().breakPlans.p1?.status).toBe('ended');
    expect(toast()?.text).toBe(b.deleted(PHONE));
    click(copy.common.undo);
    expect(store().entries.phone?.archivedAt).toBeUndefined();
    expect(store().breakPlans.p1?.status).toBe('active');
  });

  it('Bản thân lists the plan under its identity and opens the sheet; back returns to Bản thân', async () => {
    resetStores(badDay({ plans: [phonePlan({ identityId: 'i1', events: [avoided(addDays(TODAY, -1)), slip(addDays(TODAY, -2))] })] }));
    await openApp('/identities');
    const t = copy.identities;
    const planLink = screen.getByRole('link', { name: t.planRow(PHONE) });
    expect(planLink).toHaveAccessibleDescription(t.planSub(1));
    fireEvent.click(planLink);
    await settle();
    expect(hashPath()).toBe('/break/p1');
    expect(within(topDialog()).getByRole('heading', { name: b.sheet.title(PHONE) })).toBeInTheDocument();
    await goBack();
    expect(hashPath()).toBe('/identities');
  });

  it('About "Bớt một thói quen" → Chọn việc muốn bớt → the wizard; back from step 1 returns to the list', async () => {
    resetStores(badDay());
    await openApp('/about/bot');
    click(copy.about.tools.breakPick);
    await settle();
    expect(hashPath()).toBe('/break/pick');
    expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual([`${PHONE} 06:35, ở phòng ngủ`]);
    fireEvent.click(screen.getByRole('button', { name: new RegExp(`^${PHONE}`) }));
    await settle();
    expect(hashPath()).toBe('/break/new/phone/cue');
    click(copy.common.back);
    await settle();
    expect(hashPath()).toBe('/break/pick');
  });
});

describe('the demo profile plans P1 and P2 (SPEC §13.8)', () => {
  const P1 = 'Lướt điện thoại trên giường';
  const P2 = 'Xem YouTube trên sofa';
  const label = (text: string) => screen.getByRole('button', { name: new RegExp(`^\\d\\d:\\d\\d, ${text}, .*${b.row.entryActive}$`) });

  async function openDemo(path = '/') {
    resetStores(makeDemoData(TODAY, newId, NOW.toISOString()));
    useAppStore.setState({ profile: 'demo' });
    await openApp(path);
  }

  it('on Ngày: P1 asks for the review, P2 says the plan needs adjusting; both cards count in Chì', async () => {
    await openDemo();
    const p1 = rowOf(label(P1));
    expect(within(p1).getByRole('button', { name: b.row.review })).toBeInTheDocument();
    expect(within(p1).queryByRole('button', { name: b.row.check })).toBeNull();
    expect(within(p1).getByText(b.row.status(14))).toBeInTheDocument();
    expect(within(p1).getByRole('button', { name: b.row.avoidName(P1) })).toBeInTheDocument();
    const p2 = rowOf(label(P2));
    expect(within(p2).getByRole('button', { name: b.row.check })).toBeInTheDocument();
    expect(within(p2).queryByRole('button', { name: b.row.review })).toBeNull();
    expect(within(p2).getByText(b.row.status(2))).toBeInTheDocument();
    // Plan rows never fold into "{n} việc khác", and the bookend "Đi ngủ" gets no control.
    expect(screen.queryByRole('button', { name: b.row.avoidName('Đi ngủ') })).toBeNull();
  });

  it('P1 sheet: the review block, 14 avoided, one recovery, no check', async () => {
    await openDemo();
    fireEvent.click(label(P1));
    await settle();
    const sheet = topDialog();
    expect(within(sheet).getByText(b.sheet.reviewDue)).toBeInTheDocument();
    expect(within(sheet).queryByText(b.check.title)).toBeNull();
    expect(planItem('tien-do')).toHaveAccessibleDescription(b.sheet.status.avoided(14));
    await openPlanPage('tien-do');
    expect(within(topDialog()).getByText(b.sheet.recoveries(1))).toBeInTheDocument();
    await goBack();
    await openPlanPage('chinh');
    expect(within(topDialog()).getByRole('button', { name: b.sheet.whoRow })).toHaveAccessibleDescription(
      b.statementIAmNot('lướt điện thoại trước khi ra khỏi giường'),
    );
  });

  it('P2 sheet: the check with the pending task and both notes, no review; its contract names Lan', async () => {
    await openDemo();
    fireEvent.click(label(P2));
    await settle();
    const sheet = topDialog();
    expect(within(sheet).getByText(b.check.title)).toBeInTheDocument();
    expect(within(sheet).queryByText(b.sheet.reviewDue)).toBeNull();
    expect(within(sheet).getAllByRole('checkbox', { name: 'Tắt tự động phát tập tiếp theo' }).length).toBeGreaterThan(0);
    expect(within(sheet).getByText(b.slipNotes('vừa ăn tối xong; mệt sau giờ làm'))).toBeInTheDocument();
    expect(planItem('tien-do')).toHaveAccessibleDescription(b.sheet.status.avoided(2));
    await openPlanPage('cach-bot');
    fireEvent.click(within(topDialog()).getByRole('button', { name: b.sheet.contractMake }));
    await settle();
    expect(hashPath()).toMatch(/^\/break\/[^/]+\/contract$/);
    expect(screen.getByText(b.contract.partner('Lan'))).toBeInTheDocument();
  });
});

describe('a v1 document (SPEC §13.3)', () => {
  afterEach(() => stopPersistence());

  it('migrates on load with a premigrate backup, and Ngày shows the same day', async () => {
    const { breakPlans: _none, weeklyReviews: _reviews, scorecardRuns: _runs, ...v2 } = badDay();
    const v1 = { ...v2, schemaVersion: 1, entries: { ...v2.entries, phone: { ...v2.entries.phone, breakPlanId: 'reserved' } } };
    const raw = JSON.stringify(v1);
    const kv = memoryKV({ 'nep:data:real': raw });
    await act(async () => {
      await initPersistence(kv);
    });
    expect(useAppStore.getState().status).toBe('ready');
    expect(store().schemaVersion).toBe(SCHEMA_VERSION);
    expect(store().breakPlans).toEqual({});
    // v2 -> v3 on the way: the day as last saved becomes the baseline run, and no week is reviewed.
    expect(store().weeklyReviews).toEqual({});
    expect(Object.keys(store().scorecardRuns)).toEqual([BASELINE_RUN_ID]);
    expect(store().entries.phone).not.toHaveProperty('breakPlanId');
    expect(await kv.get(`nep:backup:premigrate:${NOW.toISOString()}`)).toBe(raw);

    await openApp();
    expect(phoneLabel()).toHaveAccessibleName(`06:35, ${PHONE}, đánh giá: đi ngược`);
    expect(screen.queryByRole('button', { name: b.row.avoidName(PHONE) })).toBeNull();
  });
});
